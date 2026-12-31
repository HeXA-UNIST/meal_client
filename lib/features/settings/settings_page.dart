import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:meal_client/core/telemetry/analytics.dart';
import 'package:meal_client/core/constants.dart';
import 'package:meal_client/features/home/snowfall.dart';
import 'package:meal_client/l10n/app_localizations.dart';

import 'bapu_settings.dart';
import 'locale_settings.dart';
import 'allergy/allergy_settings_page.dart';
import 'notification/notification_settings_page.dart';

Future<void>? _fontLicenseRegistrationFuture;
final _termsOfServiceUri = Uri.parse('https://meal.hexa.pro/terms-of-service');
final _privacyPolicyUri = Uri.parse('https://meal.hexa.pro/privacy-policy');

const _settingsHorizontalPadding = 16.0;
const _settingsRowHeight = 56.0;
const _settingsTwoLineRowHeight = 72.0;
const _settingsButtonRowHeight = 64.0;
const _settingsSectionDividerHeight = 20.0;
const _settingsPageTopPadding = 8.0;
const _settingsPageBottomPadding = 16.0;

ListTileThemeData _settingsListTileThemeData(ThemeData theme) =>
    ListTileThemeData(
      minTileHeight: _settingsRowHeight,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: _settingsHorizontalPadding,
      ),
      titleTextStyle: theme.textTheme.bodyLarge,
      subtitleTextStyle: theme.textTheme.bodyMedium?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.settings)),
      body: ListTileTheme(
        data: _settingsListTileThemeData(theme),
        child: ListView(
          padding: const EdgeInsets.only(top: _settingsPageTopPadding),
          children: [
            // 알레르기 경고 기능은 정식 배포 전까지 디버그 빌드에서만 노출한다.
            if (kDebugMode) ...[
              _SectionHeader(l10n.allergyWarning),
              _AllergyTile(),
              const _SectionDivider(),
            ],
            if (!kIsWeb) ...[
              _SectionHeader(l10n.mealNotifications),
              _MealNotificationTile(),
              const _SectionDivider(),
            ],
            _SectionHeader(l10n.language),
            _LanguageTile(),
            const _SectionDivider(),
            _SectionHeader(l10n.themeMode),
            _ThemeTile(),
            if (isSnowfallSeason(MealTimeConfig.toKst(DateTime.now())))
              _SnowfallTile(),
            const _SectionDivider(),
            _SectionHeader(l10n.about),
            _AppInfoTile(),
            const SizedBox(height: _settingsPageBottomPadding),
          ],
        ),
      ),
    );
  }
}

class AppInfoPage extends StatelessWidget {
  const AppInfoPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.privacyAndTerms)),
      body: ListTileTheme(
        data: _settingsListTileThemeData(theme),
        child: ListView(
          padding: const EdgeInsets.only(top: _settingsPageTopPadding),
          children: [
            _SectionHeader(l10n.privacy),
            _TelemetryTile(),
            const _SectionDivider(),
            _SectionHeader(l10n.legalAndLicenses),
            _ExternalLinkTile(
              title: l10n.termsOfService,
              uri: _termsOfServiceUri,
            ),
            _ExternalLinkTile(
              title: l10n.privacyPolicy,
              uri: _privacyPolicyUri,
            ),
            _LicenseTile(),
            const SizedBox(height: _settingsPageBottomPadding),
          ],
        ),
      ),
    );
  }
}

class _AppInfoTile extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return ListTile(
      title: Text(l10n.privacyAndTerms),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const AppInfoPage()),
      ),
    );
  }
}

class _SectionDivider extends StatelessWidget {
  const _SectionDivider();

  @override
  Widget build(BuildContext context) {
    return const Divider(
      height: _settingsSectionDividerHeight,
      indent: _settingsHorizontalPadding,
      endIndent: _settingsHorizontalPadding,
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);
  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        _settingsHorizontalPadding,
        4,
        _settingsHorizontalPadding,
        4,
      ),
      child: Semantics(
        header: true,
        child: Text(
          title,
          style: theme.textTheme.labelLarge!.copyWith(
            color: theme.colorScheme.primary,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _AllergyTile extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final count = context.watch<BapuSettings>().allergy.enabledIds.length;
    return ListTile(
      minTileHeight: _settingsTwoLineRowHeight,
      title: Text(l10n.manageAllergies),
      subtitle: Text(
        count == 0
            ? l10n.noAllergenSelected
            : l10n.allergenSelectedCount(count),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const AllergySettingsPage()),
      ),
    );
  }
}

class _MealNotificationTile extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return ListTile(
      title: Text(l10n.notificationSettings),

      trailing: const Icon(Icons.chevron_right),
      onTap: () {
        logUiClick(
          UiClickTarget.notificationSettings,
          screen: AnalyticsScreen.settings,
        );
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const MealNotificationPage()),
        );
      },
    );
  }
}

class _SegmentedButtonRow extends StatelessWidget {
  const _SegmentedButtonRow({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: _settingsButtonRowHeight),
      padding: const EdgeInsets.symmetric(
        horizontal: _settingsHorizontalPadding,
      ),
      alignment: Alignment.center,
      child: SizedBox(width: double.infinity, child: child),
    );
  }
}

class _LanguageTile extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final locale = context.select<BapuSettings, Locale>(
      (settings) => settings.locale,
    );
    final theme = Theme.of(context);
    return _SegmentedButtonRow(
      child: SegmentedButton<Locale>(
        style: ButtonStyle(
          textStyle: WidgetStateProperty.resolveWith((states) {
            return theme.textTheme.labelLarge?.copyWith(
              fontWeight: states.contains(WidgetState.selected)
                  ? FontWeight.w600
                  : null,
            );
          }),
          foregroundColor: WidgetStatePropertyAll(theme.colorScheme.onSurface),
        ),
        segments: [
          ButtonSegment(
            value: const Locale('ko'),
            label: Text(l10n.languageKorean),
          ),
          ButtonSegment(
            value: const Locale('en'),
            label: Text(l10n.languageEnglish),
          ),
        ],
        selected: {locale},
        onSelectionChanged: (values) async {
          try {
            await context.read<BapuSettings>().setLocale(values.first);
          } catch (error, stackTrace) {
            reportAppLocaleError('change', error, stackTrace);
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(AppLocalizations.of(context)!.languageSaveFailed),
              ),
            );
          }
        },
      ),
    );
  }
}

class _ThemeTile extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final themeMode = context.watch<BapuSettings>().themeMode;
    final theme = Theme.of(context);
    return _SegmentedButtonRow(
      child: SegmentedButton<ThemeMode>(
        style: ButtonStyle(
          textStyle: WidgetStateProperty.resolveWith((states) {
            return theme.textTheme.labelLarge?.copyWith(
              fontWeight: states.contains(WidgetState.selected)
                  ? FontWeight.w600
                  : null,
            );
          }),
          foregroundColor: WidgetStatePropertyAll(theme.colorScheme.onSurface),
        ),
        segments: [
          ButtonSegment(
            value: ThemeMode.system,
            label: Text(l10n.themeModeSystem),
          ),
          ButtonSegment(
            value: ThemeMode.light,
            label: Text(l10n.themeModeLight),
          ),
          ButtonSegment(value: ThemeMode.dark, label: Text(l10n.themeModeDark)),
        ],
        selected: {themeMode},
        onSelectionChanged: (v) =>
            context.read<BapuSettings>().setThemeMode(v.first),
      ),
    );
  }
}

class _SnowfallTile extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final enabled = resolveSnowfallPreference(
      context,
      context.select<BapuSettings, bool?>(
        (settings) => settings.snowfallEnabled,
      ),
    );
    final switchTile = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS
        ? SwitchListTile.adaptive
        : SwitchListTile.new;
    return switchTile(
      title: Text(l10n.snowfallEffect),
      value: enabled,
      onChanged: context.read<BapuSettings>().setSnowfallEnabled,
      activeTrackColor: Theme.of(context).colorScheme.primary,
    );
  }
}

/// 한국어 문장이 어절 중간에서 끊기지 않도록 비공백 문자 사이에 줄바꿈 방지 문자(WJ)를 넣는다.
String _keepKoreanWordBreak(String text) =>
    text.replaceAllMapped(RegExp(r'(\S)(?=\S)'), (m) => '${m[1]}\u2060');

class _TelemetryTile extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final subtitle = l10n.telemetrySettingSubtitle;
    final isKorean = Localizations.localeOf(context).languageCode == 'ko';
    final enabled = context.select<BapuSettings, bool>(
      (settings) => settings.telemetryEnabled,
    );
    final isUpdating = context.select<BapuSettings, bool>(
      (settings) => settings.isTelemetryUpdating,
    );
    final switchTile = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS
        ? SwitchListTile.adaptive
        : SwitchListTile.new;

    void showResultSnackBar(bool applied, {required bool nextEnabled}) {
      if (!context.mounted) return;
      final currentL10n = AppLocalizations.of(context)!;
      final messenger = ScaffoldMessenger.of(context);
      if (!applied) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(currentL10n.telemetryUpdateFailed)),
          );
      } else if (!nextEnabled) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(currentL10n.telemetryDisabledNotice)),
          );
      }
    }

    return switchTile(
      title: Text(l10n.telemetrySettingTitle),
      subtitle: Text(
        isKorean ? _keepKoreanWordBreak(subtitle) : subtitle,
        semanticsLabel: subtitle,
      ),
      value: enabled,
      activeTrackColor: Theme.of(context).colorScheme.primary,
      onChanged: isUpdating
          ? null
          : (value) async {
              final applied = await context
                  .read<BapuSettings>()
                  .setTelemetryEnabled(value);
              showResultSnackBar(applied, nextEnabled: value);
            },
    );
  }
}

class _ExternalLinkTile extends StatelessWidget {
  const _ExternalLinkTile({required this.title, required this.uri});

  final String title;
  final Uri uri;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      link: true,
      child: ListTile(
        title: Text(title),
        trailing: const Icon(Icons.chevron_right),
        internalAddSemanticForOnTap: false,
        onTap: () async {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        },
      ),
    );
  }
}

class _LicenseTile extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return ListTile(
      title: Text(l10n.openSourceLicenses),
      trailing: const Icon(Icons.chevron_right),
      onTap: () async {
        await (_fontLicenseRegistrationFuture ??= rootBundle
            .loadString('assets/fonts/Pretendard-License.txt')
            .then((fontLicense) {
              LicenseRegistry.addLicense(
                () => Stream<LicenseEntry>.value(
                  LicenseEntryWithLineBreaks(['Pretendard'], fontLicense),
                ),
              );
            }));
        if (!context.mounted) return;
        showLicensePage(
          context: context,
          applicationName: l10n.title,
          applicationVersion: 'Version: $appBuildName+$appBuildNumber',
          applicationLegalese: 'GPL-2.0 license.\nSource code: https://github.com/HeXA-UNIST/meal_client',
        );
      },
    );
  }
}
