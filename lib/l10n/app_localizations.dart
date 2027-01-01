import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_ko.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('ko'),
  ];

  /// No description provided for @title.
  ///
  /// In ko, this message translates to:
  /// **'밥먹어U'**
  String get title;

  /// No description provided for @close.
  ///
  /// In ko, this message translates to:
  /// **'닫기'**
  String get close;

  /// No description provided for @announcement.
  ///
  /// In ko, this message translates to:
  /// **'공지사항'**
  String get announcement;

  /// No description provided for @noAnnouncement.
  ///
  /// In ko, this message translates to:
  /// **'공지사항이 없어요.'**
  String get noAnnouncement;

  /// No description provided for @cannotLoadAnnouncement.
  ///
  /// In ko, this message translates to:
  /// **'공지사항을 불러올 수 없어요.'**
  String get cannotLoadAnnouncement;

  /// No description provided for @operationHours.
  ///
  /// In ko, this message translates to:
  /// **'운영 시간'**
  String get operationHours;

  /// No description provided for @weekday.
  ///
  /// In ko, this message translates to:
  /// **'평일'**
  String get weekday;

  /// No description provided for @weekend.
  ///
  /// In ko, this message translates to:
  /// **'주말'**
  String get weekend;

  /// No description provided for @cannotLoadOperationHours.
  ///
  /// In ko, this message translates to:
  /// **'운영 시간을 불러올 수 없어요.'**
  String get cannotLoadOperationHours;

  /// No description provided for @noOperationHours.
  ///
  /// In ko, this message translates to:
  /// **'등록된 운영 시간이 없어요.'**
  String get noOperationHours;

  /// No description provided for @contactDeveloper.
  ///
  /// In ko, this message translates to:
  /// **'개발자에게 문의하기'**
  String get contactDeveloper;

  /// No description provided for @mon.
  ///
  /// In ko, this message translates to:
  /// **'월'**
  String get mon;

  /// No description provided for @tue.
  ///
  /// In ko, this message translates to:
  /// **'화'**
  String get tue;

  /// No description provided for @wed.
  ///
  /// In ko, this message translates to:
  /// **'수'**
  String get wed;

  /// No description provided for @thu.
  ///
  /// In ko, this message translates to:
  /// **'목'**
  String get thu;

  /// No description provided for @fri.
  ///
  /// In ko, this message translates to:
  /// **'금'**
  String get fri;

  /// No description provided for @sat.
  ///
  /// In ko, this message translates to:
  /// **'토'**
  String get sat;

  /// No description provided for @sun.
  ///
  /// In ko, this message translates to:
  /// **'일'**
  String get sun;

  /// No description provided for @breakfast.
  ///
  /// In ko, this message translates to:
  /// **'아침'**
  String get breakfast;

  /// No description provided for @lunch.
  ///
  /// In ko, this message translates to:
  /// **'점심'**
  String get lunch;

  /// No description provided for @dinner.
  ///
  /// In ko, this message translates to:
  /// **'저녁'**
  String get dinner;

  /// No description provided for @cannotLoadMeal.
  ///
  /// In ko, this message translates to:
  /// **'식단 정보를 불러올 수 없어요.'**
  String get cannotLoadMeal;

  /// No description provided for @copyMenu.
  ///
  /// In ko, this message translates to:
  /// **'메뉴 복사하기'**
  String get copyMenu;

  /// No description provided for @shareMenu.
  ///
  /// In ko, this message translates to:
  /// **'메뉴 공유하기'**
  String get shareMenu;

  /// No description provided for @switchMealHint.
  ///
  /// In ko, this message translates to:
  /// **'{meal}으로 전환'**
  String switchMealHint(String meal);

  /// No description provided for @notificationPeriodTimeLabel.
  ///
  /// In ko, this message translates to:
  /// **'{period} 알림 시간'**
  String notificationPeriodTimeLabel(String period);

  /// No description provided for @mealCopied.
  ///
  /// In ko, this message translates to:
  /// **'식단을 복사했어요.'**
  String get mealCopied;

  /// No description provided for @mealCopyFailed.
  ///
  /// In ko, this message translates to:
  /// **'식단을 복사하지 못했어요.'**
  String get mealCopyFailed;

  /// No description provided for @noMeal.
  ///
  /// In ko, this message translates to:
  /// **'식단 정보가 없어요.'**
  String get noMeal;

  /// No description provided for @nextWeekPreview.
  ///
  /// In ko, this message translates to:
  /// **'다음 주 식단 미리보기'**
  String get nextWeekPreview;

  /// No description provided for @previewingNextWeek.
  ///
  /// In ko, this message translates to:
  /// **'다음 주 미리보기 중'**
  String get previewingNextWeek;

  /// No description provided for @nextWeekNotReady.
  ///
  /// In ko, this message translates to:
  /// **'다음 주 식단이 아직 준비되지 않았어요.'**
  String get nextWeekNotReady;

  /// No description provided for @language.
  ///
  /// In ko, this message translates to:
  /// **'언어 / Language'**
  String get language;

  /// No description provided for @appLanguageSettings.
  ///
  /// In ko, this message translates to:
  /// **'앱 언어 설정'**
  String get appLanguageSettings;

  /// No description provided for @languageKorean.
  ///
  /// In ko, this message translates to:
  /// **'한국어'**
  String get languageKorean;

  /// No description provided for @languageEnglish.
  ///
  /// In ko, this message translates to:
  /// **'English'**
  String get languageEnglish;

  /// No description provided for @languageSaveFailed.
  ///
  /// In ko, this message translates to:
  /// **'언어 설정을 저장하지 못했습니다. 다시 시도해 주세요.'**
  String get languageSaveFailed;

  /// No description provided for @dormitoryCafeteria.
  ///
  /// In ko, this message translates to:
  /// **'기숙사 식당'**
  String get dormitoryCafeteria;

  /// No description provided for @studentCafeteria.
  ///
  /// In ko, this message translates to:
  /// **'학생 식당'**
  String get studentCafeteria;

  /// No description provided for @facultyCafeteria.
  ///
  /// In ko, this message translates to:
  /// **'교직원 식당'**
  String get facultyCafeteria;

  /// No description provided for @menuKorean.
  ///
  /// In ko, this message translates to:
  /// **'한식'**
  String get menuKorean;

  /// No description provided for @menuHalal.
  ///
  /// In ko, this message translates to:
  /// **'할랄'**
  String get menuHalal;

  /// No description provided for @cafeteriaWithMealType.
  ///
  /// In ko, this message translates to:
  /// **'{cafeteria}({mealType})'**
  String cafeteriaWithMealType(String cafeteria, String mealType);

  /// No description provided for @menuSectionConvenience.
  ///
  /// In ko, this message translates to:
  /// **'간편식'**
  String get menuSectionConvenience;

  /// No description provided for @menuSectionSpecial.
  ///
  /// In ko, this message translates to:
  /// **'특별식'**
  String get menuSectionSpecial;

  /// No description provided for @settings.
  ///
  /// In ko, this message translates to:
  /// **'설정'**
  String get settings;

  /// No description provided for @allergyWarning.
  ///
  /// In ko, this message translates to:
  /// **'알레르기 경고'**
  String get allergyWarning;

  /// No description provided for @manageAllergies.
  ///
  /// In ko, this message translates to:
  /// **'알레르기 관리'**
  String get manageAllergies;

  /// No description provided for @allergySelectionHint.
  ///
  /// In ko, this message translates to:
  /// **'식단에서 경고를 표시할 알레르기 유발물질을 선택하세요.'**
  String get allergySelectionHint;

  /// No description provided for @allergyEggNote.
  ///
  /// In ko, this message translates to:
  /// **'난류는 가금류 알만 해당됩니다.'**
  String get allergyEggNote;

  /// No description provided for @allergyShellfishNote.
  ///
  /// In ko, this message translates to:
  /// **'조개류는 굴, 전복, 홍합을 포함합니다.'**
  String get allergyShellfishNote;

  /// No description provided for @allergyNoticeTitle.
  ///
  /// In ko, this message translates to:
  /// **'알레르기 정보 안내'**
  String get allergyNoticeTitle;

  /// No description provided for @noAllergenSelected.
  ///
  /// In ko, this message translates to:
  /// **'선택된 알레르기 없음'**
  String get noAllergenSelected;

  /// No description provided for @allergenSelectedCount.
  ///
  /// In ko, this message translates to:
  /// **'{count}개 선택됨'**
  String allergenSelectedCount(int count);

  /// No description provided for @allergenEgg.
  ///
  /// In ko, this message translates to:
  /// **'난류(계란)'**
  String get allergenEgg;

  /// No description provided for @allergenMilk.
  ///
  /// In ko, this message translates to:
  /// **'우유'**
  String get allergenMilk;

  /// No description provided for @allergenBuckwheat.
  ///
  /// In ko, this message translates to:
  /// **'메밀'**
  String get allergenBuckwheat;

  /// No description provided for @allergenPeanut.
  ///
  /// In ko, this message translates to:
  /// **'땅콩'**
  String get allergenPeanut;

  /// No description provided for @allergenSoybean.
  ///
  /// In ko, this message translates to:
  /// **'대두(콩)'**
  String get allergenSoybean;

  /// No description provided for @allergenWheat.
  ///
  /// In ko, this message translates to:
  /// **'밀'**
  String get allergenWheat;

  /// No description provided for @allergenMackerel.
  ///
  /// In ko, this message translates to:
  /// **'고등어'**
  String get allergenMackerel;

  /// No description provided for @allergenCrab.
  ///
  /// In ko, this message translates to:
  /// **'게'**
  String get allergenCrab;

  /// No description provided for @allergenShrimp.
  ///
  /// In ko, this message translates to:
  /// **'새우'**
  String get allergenShrimp;

  /// No description provided for @allergenPork.
  ///
  /// In ko, this message translates to:
  /// **'돼지고기'**
  String get allergenPork;

  /// No description provided for @allergenPeach.
  ///
  /// In ko, this message translates to:
  /// **'복숭아'**
  String get allergenPeach;

  /// No description provided for @allergenTomato.
  ///
  /// In ko, this message translates to:
  /// **'토마토'**
  String get allergenTomato;

  /// No description provided for @allergenSulfites.
  ///
  /// In ko, this message translates to:
  /// **'아황산류'**
  String get allergenSulfites;

  /// No description provided for @allergenWalnut.
  ///
  /// In ko, this message translates to:
  /// **'호두'**
  String get allergenWalnut;

  /// No description provided for @allergenChicken.
  ///
  /// In ko, this message translates to:
  /// **'닭고기'**
  String get allergenChicken;

  /// No description provided for @allergenBeef.
  ///
  /// In ko, this message translates to:
  /// **'쇠고기'**
  String get allergenBeef;

  /// No description provided for @allergenSquid.
  ///
  /// In ko, this message translates to:
  /// **'오징어'**
  String get allergenSquid;

  /// No description provided for @allergenShellfish.
  ///
  /// In ko, this message translates to:
  /// **'조개류(굴, 전복, 홍합 포함)'**
  String get allergenShellfish;

  /// No description provided for @allergenShellfishShort.
  ///
  /// In ko, this message translates to:
  /// **'조개류'**
  String get allergenShellfishShort;

  /// No description provided for @allergenPineNut.
  ///
  /// In ko, this message translates to:
  /// **'잣'**
  String get allergenPineNut;

  /// No description provided for @allergenWarningLabel.
  ///
  /// In ko, this message translates to:
  /// **'{allergens} 포함'**
  String allergenWarningLabel(String allergens);

  /// No description provided for @allergenSectionWarningLabel.
  ///
  /// In ko, this message translates to:
  /// **'이 코너에 {allergens} 포함'**
  String allergenSectionWarningLabel(String allergens);

  /// No description provided for @allergenInfoUnavailable.
  ///
  /// In ko, this message translates to:
  /// **'알레르기 정보 없음'**
  String get allergenInfoUnavailable;

  /// No description provided for @allergyNotice.
  ///
  /// In ko, this message translates to:
  /// **'밥먹어U에 표시되는 알레르기 유발물질 정보는 구내식당 식단표 기준입니다. 식단표 처리 과정에서 인접한 메뉴 간 알레르기 정보가 합쳐지거나 다른 메뉴에 표시될 수 있으며, 실제 제공되는 음식과 다를 수 있으니 섭취 전 반드시 직접 확인하세요.'**
  String get allergyNotice;

  /// No description provided for @themeMode.
  ///
  /// In ko, this message translates to:
  /// **'화면 모드'**
  String get themeMode;

  /// No description provided for @themeModeSystem.
  ///
  /// In ko, this message translates to:
  /// **'시스템'**
  String get themeModeSystem;

  /// No description provided for @themeModeLight.
  ///
  /// In ko, this message translates to:
  /// **'라이트'**
  String get themeModeLight;

  /// No description provided for @themeModeDark.
  ///
  /// In ko, this message translates to:
  /// **'다크'**
  String get themeModeDark;

  /// No description provided for @snowfallEffect.
  ///
  /// In ko, this message translates to:
  /// **'눈 내리는 효과'**
  String get snowfallEffect;

  /// No description provided for @mealNotifications.
  ///
  /// In ko, this message translates to:
  /// **'식단 알림'**
  String get mealNotifications;

  /// No description provided for @notificationSettings.
  ///
  /// In ko, this message translates to:
  /// **'알림 설정'**
  String get notificationSettings;

  /// No description provided for @notificationDescription.
  ///
  /// In ko, this message translates to:
  /// **'선택한 식당과 시간에 맞춰 푸시 알림을 보내드려요.'**
  String get notificationDescription;

  /// No description provided for @mealNotificationTitle.
  ///
  /// In ko, this message translates to:
  /// **'{cafeteria} {mealPeriod} 메뉴 알림'**
  String mealNotificationTitle(String cafeteria, String mealPeriod);

  /// No description provided for @notificationTodayBreakfast.
  ///
  /// In ko, this message translates to:
  /// **'오늘 아침'**
  String get notificationTodayBreakfast;

  /// No description provided for @notificationTodayLunch.
  ///
  /// In ko, this message translates to:
  /// **'오늘 점심'**
  String get notificationTodayLunch;

  /// No description provided for @notificationTodayDinner.
  ///
  /// In ko, this message translates to:
  /// **'오늘 저녁'**
  String get notificationTodayDinner;

  /// No description provided for @notificationTomorrowBreakfast.
  ///
  /// In ko, this message translates to:
  /// **'내일 아침'**
  String get notificationTomorrowBreakfast;

  /// No description provided for @keywordMealNotificationTitle.
  ///
  /// In ko, this message translates to:
  /// **'{period} \"{keyword}\" 메뉴가 있어요!'**
  String keywordMealNotificationTitle(String period, String keyword);

  /// No description provided for @multipleKeywordMealNotificationTitle.
  ///
  /// In ko, this message translates to:
  /// **'{period} 매칭된 메뉴가 있어요!'**
  String multipleKeywordMealNotificationTitle(String period);

  /// No description provided for @notificationKeywordLabel.
  ///
  /// In ko, this message translates to:
  /// **'키워드'**
  String get notificationKeywordLabel;

  /// No description provided for @notificationKeywordHint.
  ///
  /// In ko, this message translates to:
  /// **'메뉴 키워드를 입력하세요.'**
  String get notificationKeywordHint;

  /// No description provided for @addNotificationKeyword.
  ///
  /// In ko, this message translates to:
  /// **'키워드 추가'**
  String get addNotificationKeyword;

  /// No description provided for @notificationTimesLabel.
  ///
  /// In ko, this message translates to:
  /// **'알림 시간'**
  String get notificationTimesLabel;

  /// No description provided for @notificationTimeSelectionRequired.
  ///
  /// In ko, this message translates to:
  /// **'알림 받을 시간대를 하나 이상 켜주세요.'**
  String get notificationTimeSelectionRequired;

  /// No description provided for @notificationPeriodNight.
  ///
  /// In ko, this message translates to:
  /// **'밤 (내일 아침)'**
  String get notificationPeriodNight;

  /// No description provided for @notificationCafeteriasLabel.
  ///
  /// In ko, this message translates to:
  /// **'알림 대상 식당'**
  String get notificationCafeteriasLabel;

  /// No description provided for @notificationDaysLabel.
  ///
  /// In ko, this message translates to:
  /// **'알림 받을 요일'**
  String get notificationDaysLabel;

  /// No description provided for @privacy.
  ///
  /// In ko, this message translates to:
  /// **'개인정보'**
  String get privacy;

  /// No description provided for @telemetrySettingTitle.
  ///
  /// In ko, this message translates to:
  /// **'사용 통계 및 오류 보고서 보내기'**
  String get telemetrySettingTitle;

  /// No description provided for @telemetrySettingSubtitle.
  ///
  /// In ko, this message translates to:
  /// **'밥먹어U 개선을 위해 익명으로 사용 정보를 수집합니다.'**
  String get telemetrySettingSubtitle;

  /// No description provided for @telemetryDisabledNotice.
  ///
  /// In ko, this message translates to:
  /// **'정보 수집을 중단하고 기기 내 데이터 삭제를 요청했습니다.'**
  String get telemetryDisabledNotice;

  /// No description provided for @telemetryUpdateFailed.
  ///
  /// In ko, this message translates to:
  /// **'개인정보 설정을 적용하지 못했습니다. 다시 시도해 주세요.'**
  String get telemetryUpdateFailed;

  /// No description provided for @about.
  ///
  /// In ko, this message translates to:
  /// **'앱 정보'**
  String get about;

  /// No description provided for @privacyAndTerms.
  ///
  /// In ko, this message translates to:
  /// **'개인정보 및 약관'**
  String get privacyAndTerms;

  /// No description provided for @legalAndLicenses.
  ///
  /// In ko, this message translates to:
  /// **'약관 및 라이선스'**
  String get legalAndLicenses;

  /// No description provided for @termsOfService.
  ///
  /// In ko, this message translates to:
  /// **'서비스 이용약관'**
  String get termsOfService;

  /// No description provided for @privacyPolicy.
  ///
  /// In ko, this message translates to:
  /// **'개인정보 처리방침'**
  String get privacyPolicy;

  /// No description provided for @openSourceLicenses.
  ///
  /// In ko, this message translates to:
  /// **'오픈소스 라이선스'**
  String get openSourceLicenses;

  /// No description provided for @notificationPermissionDenied.
  ///
  /// In ko, this message translates to:
  /// **'알림 권한이 차단되었습니다. 설정에서 허용해주세요.'**
  String get notificationPermissionDenied;

  /// No description provided for @notificationPermissionUnavailable.
  ///
  /// In ko, this message translates to:
  /// **'알림이 현재 표시되지 않을 수 있습니다. 시스템 설정에서 권한을 확인해주세요.'**
  String get notificationPermissionUnavailable;

  /// No description provided for @openSystemAppSettings.
  ///
  /// In ko, this message translates to:
  /// **'설정 열기'**
  String get openSystemAppSettings;

  /// No description provided for @notificationSyncFailed.
  ///
  /// In ko, this message translates to:
  /// **'알림 설정을 적용하지 못했습니다.'**
  String get notificationSyncFailed;

  /// No description provided for @retry.
  ///
  /// In ko, this message translates to:
  /// **'다시 시도'**
  String get retry;

  /// No description provided for @cafeteriaOperating.
  ///
  /// In ko, this message translates to:
  /// **'운영 중'**
  String get cafeteriaOperating;

  /// No description provided for @cafeteriaNotOperating.
  ///
  /// In ko, this message translates to:
  /// **'운영 중이 아님'**
  String get cafeteriaNotOperating;

  /// No description provided for @exactAlarmNotificationsPaused.
  ///
  /// In ko, this message translates to:
  /// **'알람 및 리마인더 권한이 없어 식단 알림이 중단되어 있습니다. 기존 알림 설정은 유지됩니다.'**
  String get exactAlarmNotificationsPaused;

  /// No description provided for @exactAlarmPermissionRequired.
  ///
  /// In ko, this message translates to:
  /// **'식단 알림을 받으려면 알람 및 리마인더를 허용해 주세요.'**
  String get exactAlarmPermissionRequired;

  /// No description provided for @notificationPermissionRequired.
  ///
  /// In ko, this message translates to:
  /// **'식단 알림에 필요한 권한이 꺼져 있습니다. 설정에서 권한을 허용해주세요.'**
  String get notificationPermissionRequired;

  /// No description provided for @mealNotificationPermissionTitle.
  ///
  /// In ko, this message translates to:
  /// **'알림 권한 안내'**
  String get mealNotificationPermissionTitle;

  /// No description provided for @later.
  ///
  /// In ko, this message translates to:
  /// **'나중에'**
  String get later;

  /// No description provided for @openExactAlarmSettings.
  ///
  /// In ko, this message translates to:
  /// **'알람 및 리마인더 설정'**
  String get openExactAlarmSettings;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'ko'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'ko':
      return AppLocalizationsKo();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
