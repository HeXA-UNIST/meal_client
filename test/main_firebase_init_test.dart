import 'package:flutter_test/flutter_test.dart';
import 'package:meal_client/main.dart';

void main() {
  test('모바일 Firebase 초기화 실패 시 예외를 격리하고 Crashlytics 등록을 건너뛴다', () async {
    var registered = false;

    final initialized = await initializeMobileFirebaseAndCrashlytics(
      isWeb: false,
      isReleaseMode: true,
      initializeApp: () async => throw StateError('init failed'),
      hasInitializedApp: () => true,
      registerCrashlyticsHandlers: () => registered = true,
    );

    expect(initialized, isFalse);
    expect(registered, isFalse);
  });

  test('초기화 호출 후 Firebase 앱이 없으면 Crashlytics 등록을 건너뛴다', () async {
    var registered = false;

    final initialized = await initializeMobileFirebaseAndCrashlytics(
      isWeb: false,
      isReleaseMode: true,
      initializeApp: () async => null,
      hasInitializedApp: () => false,
      registerCrashlyticsHandlers: () => registered = true,
    );

    expect(initialized, isFalse);
    expect(registered, isFalse);
  });

  test('모바일 Release에서 초기화 성공 시에만 Crashlytics 전역 처리기를 등록한다', () async {
    var releaseRegistered = false;
    var debugRegistered = false;

    final releaseOk = await initializeMobileFirebaseAndCrashlytics(
      isWeb: false,
      isReleaseMode: true,
      initializeApp: () async => Object(),
      hasInitializedApp: () => true,
      registerCrashlyticsHandlers: () => releaseRegistered = true,
    );
    final debugOk = await initializeMobileFirebaseAndCrashlytics(
      isWeb: false,
      isReleaseMode: false,
      initializeApp: () async => Object(),
      hasInitializedApp: () => true,
      registerCrashlyticsHandlers: () => debugRegistered = true,
    );

    expect(releaseOk, isTrue);
    expect(releaseRegistered, isTrue);
    expect(debugOk, isTrue);
    expect(debugRegistered, isFalse);
  });

  test('사용자가 수집을 끈 경우 Crashlytics 처리기를 등록하지 않고 차단 정책을 적용한다', () async {
    var registered = false;
    var enforced = false;

    final initialized = await initializeMobileFirebaseAndCrashlytics(
      isWeb: false,
      isReleaseMode: true,
      telemetryEnabled: false,
      initializeApp: () async => Object(),
      hasInitializedApp: () => true,
      registerCrashlyticsHandlers: () => registered = true,
      enforceDisabledTelemetry: () async => enforced = true,
    );

    expect(initialized, isTrue);
    expect(registered, isFalse);
    expect(enforced, isTrue);
  });

  test('Web에서는 모바일 Firebase 초기화와 Crashlytics 등록을 실행하지 않는다', () async {
    var initCalled = false;
    var registered = false;

    final initialized = await initializeMobileFirebaseAndCrashlytics(
      isWeb: true,
      isReleaseMode: true,
      initializeApp: () async {
        initCalled = true;
        return Object();
      },
      hasInitializedApp: () => true,
      registerCrashlyticsHandlers: () => registered = true,
    );

    expect(initialized, isFalse);
    expect(initCalled, isFalse);
    expect(registered, isFalse);
  });
}
