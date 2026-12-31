import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meal_client/core/constants.dart';
import 'package:meal_client/features/home/home_app_bar.dart';
import 'package:meal_client/features/home/home_drawer.dart';
import 'package:meal_client/features/home/home_page.dart';
import 'package:meal_client/features/home/next_week_preview_page.dart';
import 'package:meal_client/features/notification/notification_platform.dart';
import 'package:meal_client/features/settings/bapu_settings.dart';
import 'package:meal_client/l10n/app_localizations.dart';
import 'package:meal_client/main.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/screenshot_fixtures.dart';

const _localesDefine = String.fromEnvironment(
  'SCREENSHOT_LOCALES',
  defaultValue: 'ko,en',
);
const _shotsDefine = String.fromEnvironment(
  'SCREENSHOT_SHOTS',
  defaultValue: '01_home_light,02_home_dark,03_next_week_light,04_operation_hours_light,05_drawer_light',
);
const _hookPort = int.fromEnvironment('SCREENSHOT_HOOK_PORT', defaultValue: 0);

Future<void> _requestHostCapture(String name) async {
  final socket = await Socket.connect('127.0.0.1', _hookPort);
  try {
    socket.write('$name\n');
    await socket.flush();
    final response = await utf8.decoder
        .bind(socket)
        .transform(const LineSplitter())
        .first;
    if (response != 'OK') {
      throw StateError('호스트 스크린샷 캡처 실패 ($name): $response');
    }
  } finally {
    await socket.close();
  }
}

Future<({List<String> locales, Set<String> shots})> _fetchHostConfig() async {
  final socket = await Socket.connect('127.0.0.1', _hookPort);
  try {
    socket.write('CONFIG\n');
    await socket.flush();
    final response = await utf8.decoder
        .bind(socket)
        .transform(const LineSplitter())
        .first;
    final decoded = jsonDecode(response) as Map<String, dynamic>;
    final locales = (decoded['locales'] as List<dynamic>)
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final shots = (decoded['shots'] as List<dynamic>)
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toSet();
    return (locales: locales, shots: shots);
  } finally {
    await socket.close();
  }
}

Future<void> _notifyHost(String message) async {
  if (_hookPort <= 0) return;
  try {
    final socket = await Socket.connect('127.0.0.1', _hookPort);
    try {
      socket.write('$message\n');
      await socket.flush();
      await utf8.decoder.bind(socket).transform(const LineSplitter()).first;
    } finally {
      await socket.close();
    }
  } catch (_) {
    // 호스트가 종료되었거나 완료 신호를 지원하지 않는 경우에는 테스트 결과를 가리지 않는다.
  }
}

List<String> _parseCsv(String raw) =>
    raw.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('스토어 목업 스크린샷 촬영', (tester) async {
    final List<String> requestedLocales;
    final Set<String> requestedShots;
    if (_hookPort > 0) {
      // 단일 빌드 바이너리를 타겟마다 재사용하기 위해 실행 시점에 호스트에서 설정을 받는다.
      final config = await _fetchHostConfig();
      requestedLocales = config.locales;
      requestedShots = config.shots;
    } else {
      requestedLocales = _parseCsv(_localesDefine);
      requestedShots = _parseCsv(_shotsDefine).toSet();
    }
    var surfaceConverted = false;

    Future<void> waitForFrameSettle({int extraMillis = 300}) async {
      await tester.pumpAndSettle();
      // 시스템 상태표시줄 아이콘 색상 전환과 합성기 반영을 기다린다.
      await Future<void>.delayed(Duration(milliseconds: extraMillis));
      await tester.pump();
    }

    Future<void> ensureSurfaceReady() async {
      if (!surfaceConverted &&
          !kIsWeb &&
          defaultTargetPlatform == TargetPlatform.android) {
        await binding.convertFlutterSurfaceToImage();
        surfaceConverted = true;
        await waitForFrameSettle();
      }
    }

    Future<void> capture(String localeCode, String shotName) async {
      final shotKey = '$localeCode/$shotName';
      if (_hookPort > 0) {
        // 호스트가 실제 Android Window Surface를 직접 캡처하므로
        // convertFlutterSurfaceToImage()로 화면을 고정시키지 않는다.
        await _requestHostCapture(shotKey);
        return;
      }
      await ensureSurfaceReady();
      await binding.takeScreenshot(shotKey);
    }

    Future<void> openDrawer() async {
      tester.state<ScaffoldState>(find.byType(Scaffold).first).openDrawer();
      await waitForFrameSettle();
    }

    try {
      for (final localeCode in requestedLocales) {
        final locale = Locale(localeCode);
        final l10n = lookupAppLocalizations(locale);

        SharedPreferences.setMockInitialValues({
          StorageKeys.snowfallEnabled: false,
          StorageKeys.themeMode: ThemeMode.light.name,
        });
        final prefs = await SharedPreferences.getInstance();

        // 네이티브 위젯·알림·텔레메트리 부수효과를 모두 차단한다.
        final settings = BapuSettings(
          prefs,
          initialLocale: locale,
          notificationPlatform: MealNotificationPlatform.unsupported,
          analyticsUserPropertiesRecorder: (_) async {},
          widgetTelemetrySnapshotReader: () async => null,
          clock: () => screenshotNowUtc,
        );
        addTearDown(settings.dispose);

        // setLocale()의 App Group/위젯 부수효과를 피하기 위해 언어마다 트리를 새로 마운트한다.
        await tester.pumpWidget(
          KeyedSubtree(
            key: ValueKey('screenshot_app_$localeCode'),
            child: ChangeNotifierProvider<BapuSettings>.value(
              value: settings,
              child: BapUApp(
                home: HomePage(
                  now: () => screenshotNowUtc,
                  loadAppInfo: () async => screenshotAppInfo(),
                  loadCachedAppInfo: () async => null,
                  loadCachedMeal: () async =>
                      screenshotCurrentWeekMealResponse(),
                  refreshMeal: () async => screenshotCurrentWeekMealResponse(),
                  refreshHomeWidgets: () async {},
                  loadDatedWeek: (_) async => screenshotNextWeekMeal(),
                ),
              ),
            ),
          ),
        );
        await waitForFrameSettle(extraMillis: 400);

        if (requestedShots.contains('01_home_light')) {
          await capture(localeCode, '01_home_light');
        }

        if (requestedShots.contains('02_home_dark')) {
          await settings.setThemeMode(ThemeMode.dark);
          await waitForFrameSettle(extraMillis: 400);
          await capture(localeCode, '02_home_dark');
          await settings.setThemeMode(ThemeMode.light);
          await waitForFrameSettle(extraMillis: 400);
        }

        if (requestedShots.contains('03_next_week_light')) {
          await openDrawer();
          await tester.tap(find.text(l10n.nextWeekPreview));
          await waitForFrameSettle(extraMillis: 400);
          // 다음 주 미리보기는 월요일 아침으로 열리므로 4개 카드가 채워진 점심으로 전환한다.
          final previewSwitch = find.descendant(
            of: find.byType(NextWeekPreviewPage),
            matching: find.byType(MealOfDaySwitchButton),
          );
          await tester.tap(previewSwitch);
          await waitForFrameSettle(extraMillis: 350);
          await capture(localeCode, '03_next_week_light');
          Navigator.of(tester.element(find.byType(NextWeekPreviewPage))).pop();
          await waitForFrameSettle(extraMillis: 400);
        }

        if (requestedShots.contains('04_operation_hours_light')) {
          await openDrawer();
          await tester.tap(find.text(l10n.operationHours));
          await waitForFrameSettle(extraMillis: 350);
          await capture(localeCode, '04_operation_hours_light');
          await tester.tap(find.text(l10n.close));
          await waitForFrameSettle();
        }

        if (requestedShots.contains('05_drawer_light')) {
          await openDrawer();
          await capture(localeCode, '05_drawer_light');
          Navigator.of(tester.element(find.byType(HomePageDrawer))).pop();
          await waitForFrameSettle();
        }
      }
      await _notifyHost('DONE');
    } catch (error) {
      final oneLine = error.toString().replaceAll(RegExp(r'\s+'), ' ');
      await _notifyHost('FAIL:$oneLine');
      rethrow;
    }
  });
}
