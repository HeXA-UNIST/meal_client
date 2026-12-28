import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meal_client/core/constants.dart';
import 'package:meal_client/core/telemetry/telemetry.dart';
import 'package:meal_client/features/notification/notification_platform.dart';
import 'package:meal_client/features/settings/bapu_settings.dart';
import 'package:meal_client/features/settings/settings_page.dart';
import 'package:meal_client/l10n/app_localizations.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  tearDown(resetTelemetrySessionState);

  testWidgets('앱 안에서 언어를 전환하면 화면에 반영한다', (tester) async {
    SharedPreferences.setMockInitialValues({StorageKeys.locale: 'ko'});
    final prefs = await SharedPreferences.getInstance();
    final settings = BapuSettings(
      prefs,
      notificationPlatform: MealNotificationPlatform.unsupported,
    );
    addTearDown(settings.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: settings,
        child: Consumer<BapuSettings>(
          builder: (context, settings, _) => MaterialApp(
            locale: settings.locale,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: const SettingsPage(),
          ),
        ),
      ),
    );
    await tester.scrollUntilVisible(find.text('English'), 150);
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(
      find.text(lookupAppLocalizations(const Locale('en')).settings),
      findsOneWidget,
    );
    await tester.tap(find.text('한국어'));
    await tester.pumpAndSettle();
    expect(
      find.text(lookupAppLocalizations(const Locale('ko')).settings),
      findsOneWidget,
    );
  });

  testWidgets('개인정보 토글은 끄기·켜기 안내 및 적용 실패 스낵바를 표시한다', (tester) async {
    SharedPreferences.setMockInitialValues({StorageKeys.locale: 'ko'});
    final prefs = await SharedPreferences.getInstance();
    final calls = <(bool, bool)>[];
    var shouldApply = true;
    final settings = BapuSettings(
      prefs,
      notificationPlatform: MealNotificationPlatform.unsupported,
      telemetryPreferenceApplier:
          ({required bool enabled, required bool clearData}) async {
            calls.add((enabled, clearData));
            return shouldApply;
          },
    );
    addTearDown(settings.dispose);
    final l10n = lookupAppLocalizations(const Locale('ko'));
    final toggleTitle = l10n.telemetrySettingTitle;
    final disabledNotice = l10n.telemetryDisabledNotice;

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: settings,
        child: MaterialApp(
          locale: settings.locale,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: const SettingsPage(),
        ),
      ),
    );

    final appInfoEntry = find.text(l10n.privacyAndTerms);
    await tester.scrollUntilVisible(appInfoEntry, 150);
    await tester.ensureVisible(appInfoEntry);
    await tester.pumpAndSettle();
    await tester.tap(appInfoEntry);
    await tester.pumpAndSettle();

    expect(find.text(l10n.termsOfService), findsOneWidget);
    expect(find.text(l10n.privacyPolicy), findsOneWidget);
    expect(find.text(l10n.openSourceLicenses), findsOneWidget);

    final toggle = find.text(toggleTitle);
    expect(toggle, findsOneWidget);
    expect(settings.telemetryEnabled, isTrue);

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(settings.telemetryEnabled, isFalse);
    expect(find.text(disabledNotice), findsOneWidget);

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(settings.telemetryEnabled, isTrue);

    shouldApply = false;
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(settings.telemetryEnabled, isTrue);
    expect(find.text(l10n.telemetryUpdateFailed), findsOneWidget);
    expect(find.text(l10n.retry), findsNothing);

    shouldApply = true;
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(settings.telemetryEnabled, isFalse);

    shouldApply = false;
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(settings.telemetryEnabled, isFalse);
    expect(find.text(l10n.telemetryUpdateFailed), findsOneWidget);
    expect(calls, [
      (false, true),
      (true, false),
      (false, true),
      (true, false),
      (false, true),
      (true, false),
      (false, false),
    ]);
  });
}
