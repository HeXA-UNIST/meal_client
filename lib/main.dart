import 'dart:async' show unawaited;

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb, kReleaseMode;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'firebase_options.dart';

import 'package:meal_client/core/native_startup.dart';
import 'package:meal_client/core/predictive_back_cupertino_page_transitions_builder.dart';
import 'package:meal_client/core/telemetry/telemetry.dart';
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

const _defaultPageTransitionsTheme = PageTransitionsTheme();

// Flutter 기본 플랫폼 전환은 유지하고 Android만 Cupertino 스타일 + Predictive Back으로 교체한다.
final _pageTransitionsTheme = PageTransitionsTheme(
  builders: {
    ..._defaultPageTransitionsTheme.builders,
    TargetPlatform.android:
        const PredictiveBackCupertinoPageTransitionsBuilder(),
  },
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
    pageTransitionsTheme: _pageTransitionsTheme,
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

  await initializeMobileFirebaseAndCrashlytics(
    isWeb: kIsWeb,
    isReleaseMode: kReleaseMode,
    telemetryEnabled: telemetryEnabled,
    initializeApp: () =>
        Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform),
    hasInitializedApp: () => Firebase.apps.isNotEmpty,
  );

  final locale = await initializeAppLocale(prefs, allowFallback: true);
  await initializeNativeServices(l10n: lookupAppLocalizations(locale));

  final settings = BapuSettings(prefs, initialLocale: locale);
  // 앱 시작 시 native pending 요청을 현재 설정에 맞춘다.
  settings.rescheduleMealNotifications();
  if (!kIsWeb) {
    unawaited(settings.syncTelemetryUserProperties());
  }

  runApp(
    ChangeNotifierProvider<BapuSettings>(
      create: (_) => settings,
      child: const BapUApp(),
    ),
  );
  unawaited(settings.startWebTelemetryOnLaunch());
}

class BapUApp extends StatelessWidget {
  const BapUApp({super.key, this.home = const HomePage()});

  /// 통합 테스트 등에서 목 데이터가 주입된 첫 화면을 지정할 때 사용한다.
  final Widget home;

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
      home: home,
    );
  }
}
