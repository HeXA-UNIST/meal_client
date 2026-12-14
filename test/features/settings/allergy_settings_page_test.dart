import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meal_client/features/settings/allergy/allergy_settings_page.dart';
import 'package:meal_client/features/settings/bapu_settings.dart';
import 'package:meal_client/l10n/app_localizations.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final language in ['ko', 'en']) {
    testWidgets('알레르기 선택과 해제 중 모든 칩의 위치와 크기가 유지된다 ($language)', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => BapuSettings(prefs),
          child: MaterialApp(
            locale: Locale(language),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const AllergySettingsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final chips = find.byType(FilterChip);
      expect(chips, findsNWidgets(19));
      List<Rect> bounds() => [
        for (var i = 0; i < 19; i++) tester.getRect(chips.at(i)),
      ];
      final initial = bounds();
      for (final index in [0, 17, 0, 17]) {
        final chip = chips.at(index);
        final selected = tester.widget<FilterChip>(chip).selected;
        await tester.tap(chip);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        expect(bounds(), initial);
        await tester.pumpAndSettle();
        expect(tester.widget<FilterChip>(chip).selected, !selected);
        expect(bounds(), initial);
      }
    });
  }
}
