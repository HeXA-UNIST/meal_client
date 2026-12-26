// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get title => 'BapU';

  @override
  String get close => 'Close';

  @override
  String get announcement => 'Announcement';

  @override
  String get noAnnouncement => 'There is no announcement.';

  @override
  String get cannotLoadAnnouncement => 'Cannot load announcement.';

  @override
  String get operationHours => 'Operation Hours';

  @override
  String get weekday => 'Weekday';

  @override
  String get weekend => 'Weekend';

  @override
  String get cannotLoadOperationHours => 'Cannot load operation hours.';

  @override
  String get noOperationHours => 'No operation hours available.';

  @override
  String get contactDeveloper => 'Contact Developer';

  @override
  String get mon => 'Mon';

  @override
  String get tue => 'Tue';

  @override
  String get wed => 'Wed';

  @override
  String get thu => 'Thu';

  @override
  String get fri => 'Fri';

  @override
  String get sat => 'Sat';

  @override
  String get sun => 'Sun';

  @override
  String get breakfast => 'Breakfast';

  @override
  String get lunch => 'Lunch';

  @override
  String get dinner => 'Dinner';

  @override
  String get cannotLoadMeal => 'Cannot load meal information.';

  @override
  String get copyMenu => 'Copy menu';

  @override
  String get mealCopied => 'Meal copied';

  @override
  String get mealCopyFailed => 'Couldn’t copy the meal.';

  @override
  String get noMeal => 'There is no meal information.';

  @override
  String get nextWeekPreview => 'Next Week\'s Menu';

  @override
  String get previewingNextWeek => 'Previewing Next Week';

  @override
  String get nextWeekNotReady => 'Next week\'s menu is not ready yet.';

  @override
  String get language => 'Language / 언어';

  @override
  String get appLanguageSettings => 'App Language Settings';

  @override
  String get languageKorean => '한국어';

  @override
  String get languageEnglish => 'English';

  @override
  String get languageSaveFailed =>
      'Couldn\'t save the language setting. Please try again.';

  @override
  String get dormitoryCafeteria => 'Dormitory';

  @override
  String get studentCafeteria => 'Student';

  @override
  String get facultyCafeteria => 'Faculty';

  @override
  String get menuKorean => 'Korean';

  @override
  String get menuHalal => 'Halal';

  @override
  String cafeteriaWithMealType(String cafeteria, String mealType) {
    return '$cafeteria ($mealType)';
  }

  @override
  String get menuSectionConvenience => 'Convenience meal';

  @override
  String get menuSectionSpecial => 'Special meal';

  @override
  String get settings => 'Settings';

  @override
  String get allergyWarning => 'Allergy Warning';

  @override
  String get manageAllergies => 'Manage Allergies';

  @override
  String get allergySelectionHint =>
      'Select the allergens you want warnings for on the menu.';

  @override
  String get allergyEggNote =>
      'Only poultry eggs are included in the egg category.';

  @override
  String get allergyShellfishNote =>
      'Molluscan shellfish include oysters, abalone, and mussels.';

  @override
  String get allergyNoticeTitle => 'About allergen information';

  @override
  String get noAllergenSelected => 'None selected';

  @override
  String allergenSelectedCount(int count) {
    return '$count selected';
  }

  @override
  String get allergenEgg => 'Egg';

  @override
  String get allergenMilk => 'Milk';

  @override
  String get allergenBuckwheat => 'Buckwheat';

  @override
  String get allergenPeanut => 'Peanut';

  @override
  String get allergenSoybean => 'Soybean';

  @override
  String get allergenWheat => 'Wheat';

  @override
  String get allergenMackerel => 'Mackerel';

  @override
  String get allergenCrab => 'Crab';

  @override
  String get allergenShrimp => 'Shrimp';

  @override
  String get allergenPork => 'Pork';

  @override
  String get allergenPeach => 'Peach';

  @override
  String get allergenTomato => 'Tomato';

  @override
  String get allergenSulfites => 'Sulfites';

  @override
  String get allergenWalnut => 'Walnut';

  @override
  String get allergenChicken => 'Chicken';

  @override
  String get allergenBeef => 'Beef';

  @override
  String get allergenSquid => 'Squid';

  @override
  String get allergenShellfish =>
      'Molluscan shellfish (incl. oyster, abalone, mussel)';

  @override
  String get allergenShellfishShort => 'Molluscan shellfish';

  @override
  String get allergenPineNut => 'Pine nut';

  @override
  String allergenWarningLabel(String allergens) {
    return 'Contains: $allergens';
  }

  @override
  String allergenSectionWarningLabel(String allergens) {
    return 'Listed for this section: $allergens';
  }

  @override
  String get allergenInfoUnavailable => 'No allergen info';

  @override
  String get allergyNotice =>
      'Allergen information shown in BapU is based on cafeteria menu sheets. When processing menu data, allergens may be combined across adjacent menu items or listed under a neighboring one, and actual ingredients may differ. Please verify directly before eating.';

  @override
  String get themeMode => 'Theme Mode';

  @override
  String get themeModeSystem => 'System';

  @override
  String get themeModeLight => 'Light';

  @override
  String get themeModeDark => 'Dark';

  @override
  String get snowfallEffect => 'Snowfall Effect';

  @override
  String get mealNotifications => 'Meal Notifications';

  @override
  String get notificationSettings => 'Notification Settings';

  @override
  String get notificationDescription =>
      'Get meal notifications for your selected cafeterias and times.';

  @override
  String mealNotificationTitle(String cafeteria, String mealPeriod) {
    return '$cafeteria $mealPeriod Menu';
  }

  @override
  String get notificationTodayBreakfast => 'Today\'s breakfast';

  @override
  String get notificationTodayLunch => 'Today\'s lunch';

  @override
  String get notificationTodayDinner => 'Today\'s dinner';

  @override
  String get notificationTomorrowBreakfast => 'Tomorrow\'s breakfast';

  @override
  String keywordMealNotificationTitle(String period, String keyword) {
    return '$period: \"$keyword\" is on the menu!';
  }

  @override
  String multipleKeywordMealNotificationTitle(String period) {
    return '$period: Matching menu items found!';
  }

  @override
  String get notificationKeywordLabel => 'Keyword';

  @override
  String get notificationKeywordHint => 'Enter a menu keyword.';

  @override
  String get addNotificationKeyword => 'Add keyword';

  @override
  String get notificationTimesLabel => 'Notification Times';

  @override
  String get notificationTimeSelectionRequired =>
      'Turn on at least one notification time.';

  @override
  String get notificationPeriodNight => 'Night (for Tomorrow Morning)';

  @override
  String get notificationCafeteriasLabel => 'Target Cafeterias';

  @override
  String get notificationDaysLabel => 'Notification Days';

  @override
  String get privacy => 'Privacy';

  @override
  String get telemetrySettingTitle => 'Usage & crash reporting';

  @override
  String get telemetrySettingSubtitle =>
      'Turning this off stops collection and deletes on-device analytics data, identifiers, and unsent crash reports.';

  @override
  String get telemetryWebSettingTitle => 'Usage analytics';

  @override
  String get telemetryWebSettingSubtitle =>
      'Turning this off stops collection and deletes browser analytics cookies and stored data.';

  @override
  String get telemetryDisabledNotice =>
      'Collection stopped and on-device data and identifiers were deleted. Previously sent records expire automatically.';

  @override
  String get telemetryWebDisabledNotice =>
      'Collection stopped and browser analytics data was deleted. Previously sent records expire automatically.';

  @override
  String get telemetryUpdateFailed =>
      'Couldn\'t apply the privacy setting. Please try again.';

  @override
  String get about => 'About';

  @override
  String get termsOfService => 'Terms of Service';

  @override
  String get privacyPolicy => 'Privacy Policy';

  @override
  String get openSourceLicenses => 'Open Source Licenses';

  @override
  String get notificationPermissionDenied =>
      'Notification permission denied. Please allow it in settings.';

  @override
  String get notificationPermissionUnavailable =>
      'Notifications may not appear. Check the permission in system settings.';

  @override
  String get openSystemAppSettings => 'Open Settings';

  @override
  String get notificationSyncFailed =>
      'Notification settings could not be applied.';

  @override
  String get retry => 'Retry';

  @override
  String get cafeteriaOperating => 'Currently open';

  @override
  String get cafeteriaNotOperating => 'Not currently open';

  @override
  String get exactAlarmNotificationsPaused =>
      'Meal notifications are paused because alarms and reminders are not allowed. Your notification preferences are preserved.';

  @override
  String get exactAlarmPermissionRequired =>
      'Allow alarms and reminders to receive meal notifications.';

  @override
  String get notificationPermissionRequired =>
      'Permissions required for meal notifications are turned off. Please allow them in settings.';

  @override
  String get mealNotificationPermissionTitle => 'Notification permissions';

  @override
  String get later => 'Later';

  @override
  String get openExactAlarmSettings => 'Alarms & reminders settings';
}
