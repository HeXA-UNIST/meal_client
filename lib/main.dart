import 'dart:async' show unawaited;

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb, kReleaseMode;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'firebase_options.dart';

import 'package:meal_client/core/native_startup.dart';
import 'package:meal_client/core/telemetry.dart';
import 'package:meal_client/core/telemetry_web_cleanup.dart';
import 'package:meal_client/l10n/app_localizations.dart';
import 'package:meal_client/features/home/home_page.dart';
import 'package:meal_client/features/settings/bapu_settings.dart';
import 'package:meal_client/features/settings/locale_settings.dart';

const mainColor = Color(0xFF00CD80);

// 기존 기본 폰트가 Medium이었으므로 가변 폰트에서도 기본 텍스트는 500을 쓴다.
const _pretendardTextTheme = TextTheme(
  displayLarge: TextStyle(fontWeight: FontWeight.w500),
  displayMedium: TextStyle(fontWeight: FontWeight.w500),
  displaySmall: TextStyle(fontWeight: FontWeight.w500),
  headlineLarge: TextStyle(fontWeight: FontWeight.w500),
  headlineMedium: TextStyle(fontWeight: FontWeight.w500),
  headlineSmall: TextStyle(fontWeight: FontWeight.w500),
  titleLarge: TextStyle(fontWeight: FontWeight.w500),
  bodyLarge: TextStyle(fontWeight: FontWeight.w500),
  bodyMedium: TextStyle(fontWeight: FontWeight.w500),
  bodySmall: TextStyle(fontWeight: FontWeight.w500),
);

ThemeData _buildTheme(Brightness brightness) {
  final isLight = brightness == Brightness.light;
  final colorScheme =
      ColorScheme.fromSeed(
        seedColor: mainColor,
        brightness: brightness,
        dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
      ).copyWith(
        onPrimaryContainer: Colors.white,
        onSurface: isLight ? const Color(0xFF131815) : const Color(0xFFF0F0F0),
        outline: isLight ? null : const Color(0xFF9E9E9E),
        outlineVariant: isLight ? null : const Color(0xFF454545),
        surface: isLight ? Colors.white : Colors.black,
        surfaceContainer: isLight
            ? const Color(0xFFFAFAFA)
            : const Color(0xFF121212),
      );
  final theme = ThemeData(
    fontFamily: 'Pretendard',
    textTheme: _pretendardTextTheme,
    primaryTextTheme: _pretendardTextTheme,
    brightness: brightness,
    colorScheme: colorScheme,
    dialogTheme: DialogThemeData(backgroundColor: colorScheme.surfaceContainer),
  );
  return theme.copyWith(
    appBarTheme: theme.appBarTheme.copyWith(
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
    ),
  );
}

// ColorScheme.fromSeed는 매 호출마다 시드 색에서 팔레트를 다시 계산해 비용이 크다.
// 테마는 밝기 외의 입력이 없으므로 한 번만 만들어 재사용한다.
final _lightTheme = _buildTheme(Brightness.light);
final _darkTheme = _buildTheme(Brightness.dark);

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final telemetryEnabled = loadTelemetryEnabled(prefs);
  setTelemetryCollectionPreference(telemetryEnabled);

  await initializeMobileFirebaseAndCrashlytics(
    isWeb: kIsWeb,
    isReleaseMode: kReleaseMode,
    telemetryEnabled: telemetryEnabled,
    initializeApp: () =>
        Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform),
    hasInitializedApp: () => Firebase.apps.isNotEmpty,
    registerCrashlyticsHandlers: installCrashlyticsErrorHandlers,
    enforceDisabledTelemetry: () =>
        applyDefaultTelemetryPreference(enabled: false, clearData: false),
  );

  final locale = await initializeAppLocale(prefs, allowFallback: true);
  await initializeNativeServices(l10n: lookupAppLocalizations(locale));

  runApp(
    ChangeNotifierProvider<BapuSettings>(
      create: (_) {
        final settings = BapuSettings(prefs, initialLocale: locale);
        // 앱 시작 시 native pending 요청을 현재 설정에 맞춘다.
        settings.rescheduleMealNotifications();
        return settings;
      },
      child: const BapUApp(),
    ),
  );
  if (kIsWeb) {
    if (telemetryEnabled && kReleaseMode) {
      // Web 측정 SDK의 네트워크 로딩을 기다리지 않고 앱을 표시한다.
      unawaited(_initializeWebAnalytics());
    } else if (!telemetryEnabled) {
      // 사용자가 수집을 끈 경우 Web SDK를 초기화하지 않고 차단 플래그만 세운다.
      setWebAnalyticsDisabledFlag(
        DefaultFirebaseOptions.web.measurementId,
        disabled: true,
      );
    }
  }
}

/// 모바일 Firebase 초기화 실패가 앱 시작을 막지 않도록 격리하고,
/// 사용자 설정이 허용된 Release 빌드에서만 Crashlytics 전역 처리기를 등록한다.
@visibleForTesting
Future<bool> initializeMobileFirebaseAndCrashlytics({
  required bool isWeb,
  required bool isReleaseMode,
  bool telemetryEnabled = true,
  required Future<Object?> Function() initializeApp,
  required bool Function() hasInitializedApp,
  required void Function() registerCrashlyticsHandlers,
  Future<void> Function()? enforceDisabledTelemetry,
}) async {
  if (isWeb) return false;
  try {
    await initializeApp();
  } catch (error, stack) {
    // 초기화 실패 시에도 식단 화면 진입을 유지한다.
    debugPrint('Mobile Firebase initialization failed: $error');
    debugPrintStack(stackTrace: stack);
    return false;
  }
  if (!hasInitializedApp()) return false;
  if (!telemetryEnabled) {
    // 네이티브 기본 수집 설정보다 사용자 거부 설정을 우선 적용하고 미전송 리포트를 지운다.
    await enforceDisabledTelemetry?.call();
    return true;
  }
  if (isReleaseMode) {
    registerCrashlyticsHandlers();
  }
  return true;
}

Future<void> _initializeWebAnalytics() async {
  try {
    if (!isTelemetryCollectionEnabled) return;
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    if (!isTelemetryCollectionEnabled) return;
    final analytics = FirebaseAnalytics.instance;
    if (await analytics.isSupported()) {
      if (!isTelemetryCollectionEnabled) return;
      // Web은 Core 초기화만으로 측정이 시작되지 않는다.
      // 광고 관련 기본값은 SDK가 로드되기 전에 index.html에서 설정한다.
      await analytics.setAnalyticsCollectionEnabled(true);
    }
  } catch (error, stack) {
    // 측정 차단이나 초기화 실패가 식단 조회까지 막지 않도록 한다.
    debugPrint('Web Analytics initialization failed: $error');
    debugPrintStack(stackTrace: stack);
  }
}

class BapUApp extends StatelessWidget {
  const BapUApp({super.key});

  @override
  Widget build(BuildContext context) {
    // 알림 설정 화면은 탭 한 번에 여러 번 notifyListeners를 호출하므로,
    // watch로 전체 MaterialApp을 다시 만들지 않고 테마와 언어 변경만 구독한다.
    final themeMode = context.select<BapuSettings, ThemeMode>(
      (settings) => settings.themeMode,
    );
    final locale = context.select<BapuSettings, Locale>(
      (settings) => settings.locale,
    );
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      onGenerateTitle: (context) => AppLocalizations.of(context)!.title,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      builder: (context, child) {
        final theme = Theme.of(context);
        return AppBarTheme(
          data: theme.appBarTheme.copyWith(
            titleTextStyle: theme.textTheme.titleLarge?.copyWith(
              color: theme.colorScheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
          child: child!,
        );
      },
      themeMode: themeMode,
      theme: _lightTheme,
      darkTheme: _darkTheme,
      home: const HomePage(),
    );
  }
}
