import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart' show FlutterError, FlutterErrorDetails;
import 'package:flutter_test/flutter_test.dart';
import 'package:meal_client/core/telemetry/analytics.dart';
import 'package:meal_client/core/telemetry/telemetry.dart';
import 'package:meal_client/domain/meal.dart';
import 'package:meal_client/features/notification/meal_notification_period.dart';
import 'package:meal_client/features/settings/notification/notification_settings.dart';

class _FakeTelemetryAdapter extends TelemetryPlatformAdapter {
  _FakeTelemetryAdapter({
    this.initialized = true,
    this.initializeSucceeds = true,
    this.webAnalyticsInitialized = false,
    this.crashlyticsCollectionEnabled = false,
    this.onSetAnalyticsConsent,
    this.onSetAnalyticsCollection,
    this.onResetAnalyticsData,
    this.onSetCrashlyticsCollection,
    this.onIsAnalyticsSupported,
  });

  bool initialized;
  final bool initializeSucceeds;
  bool webAnalyticsInitialized;
  bool? analyticsConsentGranted;
  bool? analyticsCollectionEnabled;
  int analyticsResetCount = 0;
  bool crashlyticsCollectionEnabled;
  int unsentReportsDeleted = 0;
  bool deletedWhileCrashlyticsDisabled = false;
  bool? handlersInstalled;
  final List<(String?, bool)> webDisabledFlags = [];
  int webDataCleared = 0;
  int initializeCount = 0;
  int isSupportedCount = 0;

  final Future<void> Function(bool granted)? onSetAnalyticsConsent;
  final Future<void> Function(bool enabled)? onSetAnalyticsCollection;
  final Future<void> Function()? onResetAnalyticsData;
  final Future<void> Function(bool enabled)? onSetCrashlyticsCollection;
  final Future<bool> Function()? onIsAnalyticsSupported;

  @override
  String? get webMeasurementId => 'G-TEST';
  @override
  bool hasInitializedApp() => initialized;
  @override
  Future<Object?> initializeApp() async {
    initializeCount++;
    if (initializeSucceeds) initialized = true;
    return null;
  }

  @override
  bool hasInitializedWebAnalytics() => webAnalyticsInitialized;
  @override
  void markWebAnalyticsInitialized() => webAnalyticsInitialized = true;
  @override
  Future<bool> isAnalyticsSupported() async {
    isSupportedCount++;
    if (onIsAnalyticsSupported != null) return onIsAnalyticsSupported!();
    return true;
  }

  @override
  Future<void> setAnalyticsConsent({
    required bool analyticsStorageGranted,
  }) async {
    await onSetAnalyticsConsent?.call(analyticsStorageGranted);
    analyticsConsentGranted = analyticsStorageGranted;
  }

  @override
  Future<void> setAnalyticsCollectionEnabled(bool enabled) async {
    await onSetAnalyticsCollection?.call(enabled);
    analyticsCollectionEnabled = enabled;
  }

  @override
  Future<void> resetAnalyticsData() async {
    analyticsResetCount++;
    await onResetAnalyticsData?.call();
  }

  @override
  Future<void> setCrashlyticsCollectionEnabled(bool enabled) async {
    await onSetCrashlyticsCollection?.call(enabled);
    crashlyticsCollectionEnabled = enabled;
  }

  @override
  Future<void> deleteUnsentCrashlyticsReports() async {
    unsentReportsDeleted++;
    deletedWhileCrashlyticsDisabled = !crashlyticsCollectionEnabled;
  }

  @override
  void installCrashlyticsHandlers() => handlersInstalled = true;
  @override
  void uninstallCrashlyticsHandlers() => handlersInstalled = false;
  @override
  void setWebDisabledFlag(String? measurementId, {required bool disabled}) =>
      webDisabledFlags.add((measurementId, disabled));
  @override
  Future<void> clearWebData() async => webDataCleared++;
}

void main() {
  tearDown(() {
    uninstallCrashlyticsErrorHandlers();
    resetTelemetrySessionState();
  });

  Future<bool> apply(
    _FakeTelemetryAdapter adapter, {
    required bool enabled,
    bool clearData = false,
    bool isWeb = false,
    bool isReleaseMode = true,
  }) => applyTelemetryPreference(
    enabled: enabled,
    clearData: clearData,
    isWeb: isWeb,
    isReleaseMode: isReleaseMode,
    adapter: adapter,
  );

  test('모바일 초기화는 예외를 격리하고 성공 시 허용·거부 모두 clearData=false로 재조정한다', () async {
    final calls = <(bool, bool)>[];
    expect(
      await initializeMobileFirebaseAndCrashlytics(
        isWeb: false,
        isReleaseMode: true,
        telemetryEnabled: false,
        initializeApp: () async => throw StateError('init failed'),
        hasInitializedApp: () => true,
        reconcileTelemetry: ({required enabled, required clearData}) async {
          calls.add((enabled, clearData));
          return true;
        },
      ),
      isFalse,
    );
    expect(calls, isEmpty);

    for (final enabled in [true, false]) {
      expect(
        await initializeMobileFirebaseAndCrashlytics(
          isWeb: false,
          isReleaseMode: true,
          telemetryEnabled: enabled,
          initializeApp: () async => Object(),
          hasInitializedApp: () => true,
          reconcileTelemetry: ({required enabled, required clearData}) async {
            calls.add((enabled, clearData));
            return true;
          },
        ),
        isTrue,
      );
    }
    expect(calls, [(true, false), (false, false)]);
  });

  test(
    '모바일 끄기 시 미초기화 복구, Analytics 단계별 실패 격리, Crashlytics 순서 불변식을 지킨다',
    () async {
      final uninitFail = _FakeTelemetryAdapter(
        initialized: false,
        initializeSucceeds: false,
      );
      expect(await apply(uninitFail, enabled: false, clearData: true), isFalse);
      expect(uninitFail.initializeCount, 1);
      expect(uninitFail.analyticsResetCount, 0);
      expect(uninitFail.unsentReportsDeleted, 0);

      final partialFail = _FakeTelemetryAdapter(
        crashlyticsCollectionEnabled: true,
        onSetAnalyticsConsent: (_) async => throw StateError('consent'),
        onSetAnalyticsCollection: (_) async => throw StateError('collection'),
        onResetAnalyticsData: () async => throw StateError('reset'),
      );
      expect(
        await apply(partialFail, enabled: false, clearData: true),
        isFalse,
      );
      expect(partialFail.handlersInstalled, isFalse);
      expect(partialFail.analyticsResetCount, 1);
      expect(partialFail.crashlyticsCollectionEnabled, isFalse);
      expect(partialFail.unsentReportsDeleted, 1);
      expect(partialFail.deletedWhileCrashlyticsDisabled, isTrue);

      final crashDisableFail = _FakeTelemetryAdapter(
        crashlyticsCollectionEnabled: true,
        onSetCrashlyticsCollection: (_) async => throw StateError('disable'),
      );
      expect(
        await apply(crashDisableFail, enabled: false, clearData: true),
        isFalse,
      );
      expect(crashDisableFail.unsentReportsDeleted, 0);

      // clearData=false인 다음 실행 재조정에서도 미전송 Crashlytics 보고 삭제를 수행한다.
      final nextLaunch = _FakeTelemetryAdapter(
        crashlyticsCollectionEnabled: false,
      );
      expect(await apply(nextLaunch, enabled: false), isTrue);
      expect(nextLaunch.analyticsResetCount, 0);
      expect(nextLaunch.unsentReportsDeleted, 1);
      expect(nextLaunch.deletedWhileCrashlyticsDisabled, isTrue);
    },
  );

  test('모바일 켜기는 Debug/Profile에서 비활성화하고 Release에서만 활성화한다', () async {
    final debugAdapter = _FakeTelemetryAdapter(
      crashlyticsCollectionEnabled: true,
    );
    expect(
      await apply(debugAdapter, enabled: true, isReleaseMode: false),
      isTrue,
    );
    expect(debugAdapter.handlersInstalled, isFalse);
    expect(debugAdapter.analyticsConsentGranted, isFalse);
    expect(debugAdapter.analyticsCollectionEnabled, isFalse);
    expect(debugAdapter.crashlyticsCollectionEnabled, isFalse);

    final releaseAdapter = _FakeTelemetryAdapter();
    expect(await apply(releaseAdapter, enabled: true), isTrue);
    expect(releaseAdapter.analyticsConsentGranted, isTrue);
    expect(releaseAdapter.analyticsCollectionEnabled, isTrue);
    expect(releaseAdapter.crashlyticsCollectionEnabled, isTrue);
    expect(releaseAdapter.handlersInstalled, isTrue);
  });

  test('Web은 미초기화 opt-out 시 지연 생성을 피하고 초기화 후 쿠키 정리·켜기만 수행한다', () async {
    final uninitWeb = _FakeTelemetryAdapter(webAnalyticsInitialized: false);
    expect(
      await apply(uninitWeb, enabled: false, clearData: true, isWeb: true),
      isTrue,
    );
    expect(uninitWeb.webDisabledFlags, [('G-TEST', true)]);
    expect(uninitWeb.isSupportedCount, 0);
    expect(uninitWeb.analyticsConsentGranted, isNull);
    expect(uninitWeb.webDataCleared, 1);

    final web = _FakeTelemetryAdapter(webAnalyticsInitialized: true);
    expect(
      await apply(web, enabled: false, clearData: true, isWeb: true),
      isTrue,
    );
    expect(web.analyticsConsentGranted, isFalse);
    expect(web.analyticsCollectionEnabled, isFalse);
    expect(web.analyticsResetCount, 0);
    expect(web.unsentReportsDeleted, 0);
    expect(web.webDataCleared, 1);

    expect(await apply(web, enabled: true, isWeb: true), isTrue);
    expect(web.webDisabledFlags.last, ('G-TEST', false));
    expect(web.analyticsConsentGranted, isTrue);
    expect(web.analyticsCollectionEnabled, isTrue);

    final failSupportWeb = _FakeTelemetryAdapter(
      webAnalyticsInitialized: true,
      onIsAnalyticsSupported: () async => throw StateError('support fail'),
    );
    expect(await apply(failSupportWeb, enabled: true, isWeb: true), isFalse);
    expect(failSupportWeb.webDisabledFlags.last, ('G-TEST', true));

    // consent 실패 시 collection 활성화와 초기화 마킹을 건너뛴다.
    final failConsentWeb = _FakeTelemetryAdapter(
      webAnalyticsInitialized: false,
      onSetAnalyticsConsent: (_) async => throw StateError('consent fail'),
    );
    expect(await apply(failConsentWeb, enabled: true, isWeb: true), isFalse);
    expect(failConsentWeb.analyticsCollectionEnabled, isNull);
    expect(failConsentWeb.hasInitializedWebAnalytics(), isFalse);
    expect(failConsentWeb.webDisabledFlags.last, ('G-TEST', true));

    final failLaunchConsentWeb = _FakeTelemetryAdapter(
      webAnalyticsInitialized: false,
      onSetAnalyticsConsent: (_) async => throw StateError('consent fail'),
    );
    setTelemetryCollectionPreference(true);
    await initializeWebAnalytics(adapter: failLaunchConsentWeb);
    expect(failLaunchConsentWeb.analyticsCollectionEnabled, isNull);
    expect(failLaunchConsentWeb.hasInitializedWebAnalytics(), isFalse);
  });

  test('bapuAnalyticsCookieNames는 BapU 전용 접두사와 측정 ID 쿠키만 포함한다', () {
    final cookies = bapuAnalyticsCookieNames(measurementId: 'G-K3448XSP5T');
    expect(cookies.hostOnlyNames, {
      'bapu_ga',
      'bapu__ga',
      'bapu_ga_K3448XSP5T',
      'bapu__ga_K3448XSP5T',
    });
    expect(cookies.legacyDomainNames, {'_ga_K3448XSP5T'});
  });

  test('Crashlytics 전역 오류 처리기 등록·해제는 멱등하며 외부 교체 처리기를 보존한다', () {
    final origFlutter = FlutterError.onError;
    final origPlatform = PlatformDispatcher.instance.onError;
    void sentinelFlutter(FlutterErrorDetails _) {}
    void otherFlutter(FlutterErrorDetails _) {}
    bool sentinelPlatform(Object _, StackTrace _) => false;
    bool otherPlatform(Object _, StackTrace _) => true;
    FlutterError.onError = sentinelFlutter;
    PlatformDispatcher.instance.onError = sentinelPlatform;

    try {
      installCrashlyticsErrorHandlers();
      final installedFlutter = FlutterError.onError;
      final installedPlatform = PlatformDispatcher.instance.onError;
      installCrashlyticsErrorHandlers();
      expect(FlutterError.onError, same(installedFlutter));
      expect(PlatformDispatcher.instance.onError, same(installedPlatform));

      uninstallCrashlyticsErrorHandlers();
      uninstallCrashlyticsErrorHandlers();
      expect(FlutterError.onError, same(sentinelFlutter));
      expect(PlatformDispatcher.instance.onError, same(sentinelPlatform));

      installCrashlyticsErrorHandlers();
      FlutterError.onError = otherFlutter;
      PlatformDispatcher.instance.onError = otherPlatform;
      uninstallCrashlyticsErrorHandlers();
      expect(FlutterError.onError, same(otherFlutter));
      expect(PlatformDispatcher.instance.onError, same(otherPlatform));
    } finally {
      FlutterError.onError = origFlutter;
      PlatformDispatcher.instance.onError = origPlatform;
    }
  });

  test(
    'recordUiClick은 opt-out, 비릴리스, Web 미초기화 및 비동기 opt-out 경합 시 전송하지 않는다',
    () async {
      final events = <String>[];
      Future<void> click({
        bool isWeb = false,
        bool isReleaseMode = true,
        bool webInit = true,
        Future<bool> Function()? isSupported,
      }) => recordUiClick(
        UiClickTarget.settings,
        screen: AnalyticsScreen.home,
        isWeb: isWeb,
        isReleaseMode: isReleaseMode,
        hasInitializedApp: () => true,
        hasInitializedWebAnalytics: () => webInit,
        isAnalyticsSupported: isSupported,
        logEvent: (name, _) async => events.add(name),
      );

      setTelemetryCollectionPreference(false);
      await click();
      setTelemetryCollectionPreference(true);
      await click(isReleaseMode: false);
      await click(
        isWeb: true,
        webInit: false,
        isSupported: () async => fail('초기화 전 isSupported 호출 금지'),
      );

      final pending = Completer<bool>();
      final race = click(isWeb: true, isSupported: () => pending.future);
      setTelemetryCollectionPreference(false);
      pending.complete(true);
      await race;
      expect(events, isEmpty);

      setTelemetryCollectionPreference(true);
      await click();
      expect(events, ['ui_click']);
    },
  );

  group('Analytics 사용자 속성', () {
    test('설정 스냅샷을 플랫폼별 사용자 속성으로 직렬화하고 길이 제한을 지킨다', () {
      final allNotification = NotificationSettings(
        enabled: true,
        alertTimes: {
          for (final period in MealNotificationPeriod.values)
            period: period.defaultSlot,
        },
        cafeterias: const {Cafeteria.student, Cafeteria.faculty},
        dormMenuTypes: const {DormMenuType.korean, DormMenuType.halal},
      );

      final androidProps = buildSettingsAnalyticsUserProperties(
        themeMode: 'dark',
        languageCode: 'ko',
        allergyEnabledIds: const {1, 5, 10},
        notification: allNotification,
        includeMobileFeatures: true,
        widgetSnapshot: (
          hasWidget: true,
          androidSizes: const [
            '2x2',
            '2x2',
            '3x2',
            '4x2',
            '5x2',
            '6x2',
            '7x2',
            '8x2',
            '9x2',
            '10x2',
            '11x2',
          ],
        ),
      );
      expect(androidProps['theme_mode'], 'dark');
      expect(androidProps['app_locale'], 'ko');
      expect(androidProps['allergy_enabled'], 'true');
      expect(androidProps['allergy_count'], '3');
      expect(androidProps['notif_enabled'], 'true');
      expect(androidProps['notif_periods'], 'morning,lunch,dinner,night');
      expect(
        androidProps['notif_cafeterias'],
        'dorm_ko,dorm_halal,student,faculty',
      );
      expect(androidProps['has_home_widget'], 'true');
      expect(
        androidProps['android_widget_sizes']!.length,
        lessThanOrEqualTo(36),
      );
      expect(
        androidProps['android_widget_sizes'],
        startsWith('2x2,3x2,4x2,5x2,6x2,7x2,8x2,9x2'),
      );

      final iosProps = buildSettingsAnalyticsUserProperties(
        themeMode: 'light',
        languageCode: 'en',
        allergyEnabledIds: const {},
        notification: NotificationSettings(enabled: false),
        includeMobileFeatures: true,
        widgetSnapshot: (hasWidget: false, androidSizes: null),
      );
      expect(iosProps['allergy_enabled'], 'false');
      expect(iosProps['allergy_count'], '0');
      expect(iosProps['notif_enabled'], 'false');
      expect(iosProps['notif_periods'], 'none');
      expect(iosProps['notif_cafeterias'], 'none');
      expect(iosProps['has_home_widget'], 'false');
      expect(iosProps.containsKey('android_widget_sizes'), isFalse);

      final unknownAndroidWidgetProps = buildWidgetAnalyticsUserProperties((
        hasWidget: true,
        androidSizes: const [],
      ));
      expect(unknownAndroidWidgetProps, {
        'has_home_widget': 'true',
        'android_widget_sizes': 'unknown',
      });

      final webProps = buildSettingsAnalyticsUserProperties(
        themeMode: 'system',
        languageCode: 'ko',
        allergyEnabledIds: const {2},
        notification: allNotification,
        includeMobileFeatures: false,
      );
      expect(webProps.keys.toSet(), {
        'theme_mode',
        'app_locale',
        'allergy_enabled',
        'allergy_count',
      });
    });

    test('사용자 속성 전송은 Release+허용 시에만 동작하고 Web 미초기화 시 차단한다', () async {
      final recorded = <String, String?>{};
      setTelemetryCollectionPreference(false);
      await recordAnalyticsUserProperties(
        const {'theme_mode': 'dark'},
        isWeb: false,
        isReleaseMode: true,
        hasInitializedApp: () => true,
        setUserProperty: (name, value) async => recorded[name] = value,
      );
      expect(recorded, isEmpty);

      setTelemetryCollectionPreference(true);
      await recordAnalyticsUserProperties(
        const {'theme_mode': 'dark'},
        isWeb: false,
        isReleaseMode: false,
        hasInitializedApp: () => true,
        setUserProperty: (name, value) async => recorded[name] = value,
      );
      expect(recorded, isEmpty);

      await recordAnalyticsUserProperties(
        const {'theme_mode': 'dark'},
        isWeb: true,
        isReleaseMode: true,
        hasInitializedApp: () => true,
        hasInitializedWebAnalytics: () => false,
        setUserProperty: (name, value) async => recorded[name] = value,
      );
      expect(recorded, isEmpty);

      await recordAnalyticsUserProperties(
        const {'theme_mode': 'dark', 'app_locale': 'en'},
        isWeb: true,
        isReleaseMode: true,
        hasInitializedApp: () => true,
        hasInitializedWebAnalytics: () => true,
        isAnalyticsSupported: () async => true,
        setUserProperty: (name, value) async => recorded[name] = value,
      );
      expect(recorded, {'theme_mode': 'dark', 'app_locale': 'en'});
    });
  });
}
