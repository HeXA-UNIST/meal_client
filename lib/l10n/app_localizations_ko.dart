// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Korean (`ko`).
class AppLocalizationsKo extends AppLocalizations {
  AppLocalizationsKo([String locale = 'ko']) : super(locale);

  @override
  String get title => '밥먹어U';

  @override
  String get close => '닫기';

  @override
  String get announcement => '공지사항';

  @override
  String get noAnnouncement => '공지사항이 없어요.';

  @override
  String get cannotLoadAnnouncement => '공지사항을 불러올 수 없어요.';

  @override
  String get operationHours => '운영 시간';

  @override
  String get weekday => '평일';

  @override
  String get weekend => '주말';

  @override
  String get cannotLoadOperationHours => '운영 시간을 불러올 수 없어요.';

  @override
  String get noOperationHours => '등록된 운영 시간이 없어요.';

  @override
  String get contactDeveloper => '개발자에게 문의하기';

  @override
  String get mon => '월';

  @override
  String get tue => '화';

  @override
  String get wed => '수';

  @override
  String get thu => '목';

  @override
  String get fri => '금';

  @override
  String get sat => '토';

  @override
  String get sun => '일';

  @override
  String get breakfast => '아침';

  @override
  String get lunch => '점심';

  @override
  String get dinner => '저녁';

  @override
  String get cannotLoadMeal => '식단 정보를 불러올 수 없어요.';

  @override
  String get copyMenu => '메뉴 복사하기';

  @override
  String get mealCopied => '식단을 복사했어요.';

  @override
  String get mealCopyFailed => '식단을 복사하지 못했어요.';

  @override
  String get noMeal => '식단 정보가 없어요.';

  @override
  String get nextWeekPreview => '다음 주 식단 미리보기';

  @override
  String get previewingNextWeek => '다음 주 미리보기 중';

  @override
  String get nextWeekNotReady => '다음 주 식단이 아직 준비되지 않았어요.';

  @override
  String get language => '언어 / Language';

  @override
  String get appLanguageSettings => '앱 언어 설정';

  @override
  String get languageKorean => '한국어';

  @override
  String get languageEnglish => 'English';

  @override
  String get languageSaveFailed => '언어 설정을 저장하지 못했습니다. 다시 시도해 주세요.';

  @override
  String get dormitoryCafeteria => '기숙사 식당';

  @override
  String get studentCafeteria => '학생 식당';

  @override
  String get facultyCafeteria => '교직원 식당';

  @override
  String get menuKorean => '한식';

  @override
  String get menuHalal => '할랄';

  @override
  String cafeteriaWithMealType(String cafeteria, String mealType) {
    return '$cafeteria($mealType)';
  }

  @override
  String get menuSectionConvenience => '간편식';

  @override
  String get menuSectionSpecial => '특별식';

  @override
  String get settings => '설정';

  @override
  String get allergyWarning => '알레르기 경고';

  @override
  String get manageAllergies => '알레르기 관리';

  @override
  String get allergySelectionHint => '식단에서 경고를 표시할 알레르기 유발물질을 선택하세요.';

  @override
  String get allergyEggNote => '난류는 가금류 알만 해당됩니다.';

  @override
  String get allergyShellfishNote => '조개류는 굴, 전복, 홍합을 포함합니다.';

  @override
  String get allergyNoticeTitle => '알레르기 정보 안내';

  @override
  String get noAllergenSelected => '선택된 알레르기 없음';

  @override
  String allergenSelectedCount(int count) {
    return '$count개 선택됨';
  }

  @override
  String get allergenEgg => '난류(계란)';

  @override
  String get allergenMilk => '우유';

  @override
  String get allergenBuckwheat => '메밀';

  @override
  String get allergenPeanut => '땅콩';

  @override
  String get allergenSoybean => '대두(콩)';

  @override
  String get allergenWheat => '밀';

  @override
  String get allergenMackerel => '고등어';

  @override
  String get allergenCrab => '게';

  @override
  String get allergenShrimp => '새우';

  @override
  String get allergenPork => '돼지고기';

  @override
  String get allergenPeach => '복숭아';

  @override
  String get allergenTomato => '토마토';

  @override
  String get allergenSulfites => '아황산류';

  @override
  String get allergenWalnut => '호두';

  @override
  String get allergenChicken => '닭고기';

  @override
  String get allergenBeef => '쇠고기';

  @override
  String get allergenSquid => '오징어';

  @override
  String get allergenShellfish => '조개류(굴, 전복, 홍합 포함)';

  @override
  String get allergenShellfishShort => '조개류';

  @override
  String get allergenPineNut => '잣';

  @override
  String allergenWarningLabel(String allergens) {
    return '$allergens 포함';
  }

  @override
  String allergenSectionWarningLabel(String allergens) {
    return '이 코너에 $allergens 포함';
  }

  @override
  String get allergenInfoUnavailable => '알레르기 정보 없음';

  @override
  String get allergyNotice =>
      '밥먹어U에 표시되는 알레르기 유발물질 정보는 구내식당 식단표 기준입니다. 식단표 처리 과정에서 인접한 메뉴 간 알레르기 정보가 합쳐지거나 다른 메뉴에 표시될 수 있으며, 실제 제공되는 음식과 다를 수 있으니 섭취 전 반드시 직접 확인하세요.';

  @override
  String get themeMode => '화면 모드';

  @override
  String get themeModeSystem => '시스템';

  @override
  String get themeModeLight => '라이트';

  @override
  String get themeModeDark => '다크';

  @override
  String get snowfallEffect => '눈 내리는 효과';

  @override
  String get mealNotifications => '식단 알림';

  @override
  String get notificationSettings => '알림 설정';

  @override
  String get notificationDescription => '선택한 식당과 시간에 맞춰 푸시 알림을 보내드려요.';

  @override
  String mealNotificationTitle(String cafeteria, String mealPeriod) {
    return '$cafeteria $mealPeriod 메뉴 알림';
  }

  @override
  String get notificationTodayBreakfast => '오늘 아침';

  @override
  String get notificationTodayLunch => '오늘 점심';

  @override
  String get notificationTodayDinner => '오늘 저녁';

  @override
  String get notificationTomorrowBreakfast => '내일 아침';

  @override
  String keywordMealNotificationTitle(String period, String keyword) {
    return '$period \"$keyword\" 메뉴가 있어요!';
  }

  @override
  String multipleKeywordMealNotificationTitle(String period) {
    return '$period 매칭된 메뉴가 있어요!';
  }

  @override
  String get notificationKeywordLabel => '키워드';

  @override
  String get notificationKeywordHint => '메뉴 키워드를 입력하세요.';

  @override
  String get addNotificationKeyword => '키워드 추가';

  @override
  String get notificationTimesLabel => '알림 시간';

  @override
  String get notificationTimeSelectionRequired => '알림 받을 시간대를 하나 이상 켜주세요.';

  @override
  String get notificationPeriodNight => '밤 (내일 아침)';

  @override
  String get notificationCafeteriasLabel => '알림 대상 식당';

  @override
  String get notificationDaysLabel => '알림 받을 요일';

  @override
  String get privacy => '개인정보';

  @override
  String get telemetrySettingTitle => '사용 통계 및 오류 보고';

  @override
  String get telemetrySettingSubtitle =>
      '끄면 수집을 중단하고 기기 내 분석 데이터·식별자와 미전송 오류 보고를 삭제합니다.';

  @override
  String get telemetryWebSettingTitle => '사용 통계 수집';

  @override
  String get telemetryWebSettingSubtitle =>
      '끄면 수집을 중단하고 브라우저의 분석 쿠키와 저장 데이터를 삭제합니다.';

  @override
  String get telemetryDisabledNotice =>
      '수집을 중단하고 기기 내 데이터와 식별자를 삭제했습니다. 이미 전송된 기록은 보관 기간 후 자동 삭제됩니다.';

  @override
  String get telemetryWebDisabledNotice =>
      '수집을 중단하고 브라우저 내 분석 데이터를 삭제했습니다. 이미 전송된 기록은 보관 기간 후 자동 삭제됩니다.';

  @override
  String get telemetryUpdateFailed => '개인정보 설정을 적용하지 못했습니다. 다시 시도해 주세요.';

  @override
  String get about => '앱 정보';

  @override
  String get termsOfService => '서비스 이용약관';

  @override
  String get privacyPolicy => '개인정보 처리방침';

  @override
  String get openSourceLicenses => '오픈소스 라이선스';

  @override
  String get notificationPermissionDenied => '알림 권한이 차단되었습니다. 설정에서 허용해주세요.';

  @override
  String get notificationPermissionUnavailable =>
      '알림이 현재 표시되지 않을 수 있습니다. 시스템 설정에서 권한을 확인해주세요.';

  @override
  String get openSystemAppSettings => '설정 열기';

  @override
  String get notificationSyncFailed => '알림 설정을 적용하지 못했습니다.';

  @override
  String get retry => '다시 시도';

  @override
  String get cafeteriaOperating => '운영 중';

  @override
  String get cafeteriaNotOperating => '운영 중이 아님';

  @override
  String get exactAlarmNotificationsPaused =>
      '알람 및 리마인더 권한이 없어 식단 알림이 중단되어 있습니다. 기존 알림 설정은 유지됩니다.';

  @override
  String get exactAlarmPermissionRequired => '식단 알림을 받으려면 알람 및 리마인더를 허용해 주세요.';

  @override
  String get notificationPermissionRequired =>
      '식단 알림에 필요한 권한이 꺼져 있습니다. 설정에서 권한을 허용해주세요.';

  @override
  String get mealNotificationPermissionTitle => '알림 권한 안내';

  @override
  String get later => '나중에';

  @override
  String get openExactAlarmSettings => '알람 및 리마인더 설정';
}
