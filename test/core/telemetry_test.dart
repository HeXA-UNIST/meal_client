import 'package:flutter_test/flutter_test.dart';
import 'package:meal_client/core/telemetry.dart';

void main() {
  tearDown(() {
    setTelemetryCollectionPreference(true);
  });

  test('모바일 끄기 시 수집 중단 후 데이터 삭제와 Crashlytics 순서를 지킨다', () async {
    final calls = <String>[];

    final ok = await applyTelemetryPreference(
      enabled: false,
      clearData: true,
      isWeb: false,
      isReleaseMode: true,
      hasInitializedApp: () => true,
      initializeApp: () async => calls.add('init'),
      isAnalyticsSupported: () async => true,
      setAnalyticsConsent: ({required analyticsStorageGranted}) async {
        calls.add('analytics_consent:$analyticsStorageGranted');
      },
      setAnalyticsCollectionEnabled: (value) async {
        calls.add('analytics_collection:$value');
      },
      resetAnalyticsData: () async => calls.add('analytics_reset'),
      setCrashlyticsCollectionEnabled: (value) async {
        calls.add('crashlytics_collection:$value');
      },
      deleteUnsentCrashlyticsReports: () async =>
          calls.add('crashlytics_delete'),
      installCrashlyticsHandlers: () => calls.add('install_handlers'),
      uninstallCrashlyticsHandlers: () => calls.add('uninstall_handlers'),
      setWebDisabledFlag: (id, {required disabled}) =>
          calls.add('web_flag:$id:$disabled'),
      clearWebData: () async => calls.add('web_clear'),
      webMeasurementId: 'G-TEST',
    );

    expect(ok, isTrue);
    expect(isTelemetryCollectionEnabled, isFalse);
    expect(calls, [
      'uninstall_handlers',
      'analytics_consent:false',
      'analytics_collection:false',
      'analytics_reset',
      'crashlytics_collection:false',
      'crashlytics_delete',
    ]);
  });

  test('Analytics 삭제가 실패해도 Crashlytics 비활성화와 삭제를 계속 수행한다', () async {
    final calls = <String>[];

    final ok = await applyTelemetryPreference(
      enabled: false,
      clearData: true,
      isWeb: false,
      isReleaseMode: true,
      hasInitializedApp: () => true,
      initializeApp: () async => null,
      isAnalyticsSupported: () async => true,
      setAnalyticsConsent: ({required analyticsStorageGranted}) async {},
      setAnalyticsCollectionEnabled: (value) async {},
      resetAnalyticsData: () async => throw StateError('reset failed'),
      setCrashlyticsCollectionEnabled: (value) async {
        calls.add('crashlytics_collection:$value');
      },
      deleteUnsentCrashlyticsReports: () async =>
          calls.add('crashlytics_delete'),
      installCrashlyticsHandlers: () {},
      uninstallCrashlyticsHandlers: () => calls.add('uninstall_handlers'),
      setWebDisabledFlag: (id, {required disabled}) {},
      clearWebData: () async {},
      webMeasurementId: 'G-TEST',
    );

    expect(ok, isFalse);
    expect(isTelemetryCollectionEnabled, isFalse);
    expect(calls, [
      'uninstall_handlers',
      'crashlytics_collection:false',
      'crashlytics_delete',
    ]);
  });

  test('모바일 Debug/Profile에서는 켜더라도 Crashlytics 수집을 활성화하지 않는다', () async {
    final calls = <String>[];

    final ok = await applyTelemetryPreference(
      enabled: true,
      clearData: false,
      isWeb: false,
      isReleaseMode: false,
      hasInitializedApp: () => true,
      initializeApp: () async => null,
      isAnalyticsSupported: () async => true,
      setAnalyticsConsent: ({required analyticsStorageGranted}) async {
        calls.add('analytics_consent:$analyticsStorageGranted');
      },
      setAnalyticsCollectionEnabled: (value) async {
        calls.add('analytics_collection:$value');
      },
      resetAnalyticsData: () async => calls.add('analytics_reset'),
      setCrashlyticsCollectionEnabled: (value) async {
        calls.add('crashlytics_collection:$value');
      },
      deleteUnsentCrashlyticsReports: () async =>
          calls.add('crashlytics_delete'),
      installCrashlyticsHandlers: () => calls.add('install_handlers'),
      uninstallCrashlyticsHandlers: () => calls.add('uninstall_handlers'),
      setWebDisabledFlag: (id, {required disabled}) {},
      clearWebData: () async {},
      webMeasurementId: 'G-TEST',
    );

    expect(ok, isTrue);
    expect(isTelemetryCollectionEnabled, isTrue);
    expect(calls, [
      'analytics_consent:true',
      'analytics_collection:true',
      'crashlytics_collection:false',
      'uninstall_handlers',
    ]);
  });

  test('모바일 Release에서 켜면 Analytics와 Crashlytics 및 오류 처리기를 모두 활성화한다', () async {
    final calls = <String>[];

    final ok = await applyTelemetryPreference(
      enabled: true,
      clearData: false,
      isWeb: false,
      isReleaseMode: true,
      hasInitializedApp: () => true,
      initializeApp: () async => null,
      isAnalyticsSupported: () async => true,
      setAnalyticsConsent: ({required analyticsStorageGranted}) async {
        calls.add('analytics_consent:$analyticsStorageGranted');
      },
      setAnalyticsCollectionEnabled: (value) async {
        calls.add('analytics_collection:$value');
      },
      resetAnalyticsData: () async {},
      setCrashlyticsCollectionEnabled: (value) async {
        calls.add('crashlytics_collection:$value');
      },
      deleteUnsentCrashlyticsReports: () async {},
      installCrashlyticsHandlers: () => calls.add('install_handlers'),
      uninstallCrashlyticsHandlers: () => calls.add('uninstall_handlers'),
      setWebDisabledFlag: (id, {required disabled}) {},
      clearWebData: () async {},
      webMeasurementId: 'G-TEST',
    );

    expect(ok, isTrue);
    expect(calls, [
      'analytics_consent:true',
      'analytics_collection:true',
      'crashlytics_collection:true',
      'install_handlers',
    ]);
  });

  test(
    'Web 끄기 시 차단 플래그와 브라우저 정리를 수행하고 resetAnalyticsData와 Crashlytics는 호출하지 않는다',
    () async {
      final calls = <String>[];

      final disableOk = await applyTelemetryPreference(
        enabled: false,
        clearData: true,
        isWeb: true,
        isReleaseMode: true,
        hasInitializedApp: () => true,
        initializeApp: () async => calls.add('init'),
        isAnalyticsSupported: () async => true,
        setAnalyticsConsent: ({required analyticsStorageGranted}) async {
          calls.add('analytics_consent:$analyticsStorageGranted');
        },
        setAnalyticsCollectionEnabled: (value) async {
          calls.add('analytics_collection:$value');
        },
        resetAnalyticsData: () async => calls.add('analytics_reset'),
        setCrashlyticsCollectionEnabled: (value) async {
          calls.add('crashlytics_collection:$value');
        },
        deleteUnsentCrashlyticsReports: () async =>
            calls.add('crashlytics_delete'),
        installCrashlyticsHandlers: () => calls.add('install_handlers'),
        uninstallCrashlyticsHandlers: () => calls.add('uninstall_handlers'),
        setWebDisabledFlag: (id, {required disabled}) =>
            calls.add('web_flag:$id:$disabled'),
        clearWebData: () async => calls.add('web_clear'),
        webMeasurementId: 'G-TEST',
      );

      expect(disableOk, isTrue);
      expect(calls, [
        'web_flag:G-TEST:true',
        'analytics_consent:false',
        'analytics_collection:false',
        'web_clear',
      ]);

      calls.clear();
      final enableOk = await applyTelemetryPreference(
        enabled: true,
        clearData: false,
        isWeb: true,
        isReleaseMode: true,
        hasInitializedApp: () => true,
        initializeApp: () async => calls.add('init'),
        isAnalyticsSupported: () async => true,
        setAnalyticsConsent: ({required analyticsStorageGranted}) async {
          calls.add('analytics_consent:$analyticsStorageGranted');
        },
        setAnalyticsCollectionEnabled: (value) async {
          calls.add('analytics_collection:$value');
        },
        resetAnalyticsData: () async => calls.add('analytics_reset'),
        setCrashlyticsCollectionEnabled: (value) async {
          calls.add('crashlytics_collection:$value');
        },
        deleteUnsentCrashlyticsReports: () async =>
            calls.add('crashlytics_delete'),
        installCrashlyticsHandlers: () => calls.add('install_handlers'),
        uninstallCrashlyticsHandlers: () => calls.add('uninstall_handlers'),
        setWebDisabledFlag: (id, {required disabled}) =>
            calls.add('web_flag:$id:$disabled'),
        clearWebData: () async => calls.add('web_clear'),
        webMeasurementId: 'G-TEST',
      );

      expect(enableOk, isTrue);
      expect(calls, [
        'web_flag:G-TEST:false',
        'analytics_consent:true',
        'analytics_collection:true',
      ]);
    },
  );
}
