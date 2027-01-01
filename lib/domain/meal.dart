import 'dart:convert';

import 'allergen.dart';

WeekMeal parseRawMeal(String jsonStr) {
  final root = _requiredMap(jsonDecode(jsonStr), 'root');
  final weekMeal = WeekMeal.empty();
  final data = _requiredList(root['data'], 'data');

  for (final cafeteriaValue in data) {
    final cafeteriaJson = _requiredMap(cafeteriaValue, 'data[]');
    final cafeteria = Cafeteria.fromApiKey(
      _requiredString(cafeteriaJson['cafeteria'], 'data[].cafeteria'),
    );
    final meals = _requiredList(cafeteriaJson['meals'], 'data[].meals');

    for (final mealValue in meals) {
      final mealJson = _requiredMap(mealValue, 'data[].meals[]');
      final dayOfWeek = DayOfWeek.fromApiKey(
        _requiredString(mealJson['dayOfWeek'], 'data[].meals[].dayOfWeek'),
      );
      final mealOfDay = MealOfDay.fromApiKey(
        _requiredString(mealJson['timeType'], 'data[].meals[].timeType'),
      );
      // 필드가 생략된 이전 데이터는 false다. 값이 있으면 null·문자열·숫자를
      // 참/거짓으로 변환하지 않고 bool만 허용한다.
      final mealIsClosed = mealJson.containsKey('isClosed')
          ? _requiredBool(mealJson['isClosed'], 'data[].meals[].isClosed')
          : false;
      final cafeteriaMeals = weekMeal[dayOfWeek][mealOfDay][cafeteria];
      final menuGroups = _requiredList(
        mealJson['menusByType'],
        'data[].meals[].menusByType',
      );

      for (final groupValue in menuGroups) {
        final groupJson = _requiredMap(
          groupValue,
          'data[].meals[].menusByType[]',
        );
        final menuType = _requiredString(
          groupJson['menuType'],
          'data[].meals[].menusByType[].menuType',
        );
        // 그룹(한식·할랄)별 휴무 플래그가 있으면 우선하고, 생략된 이전 데이터는
        // 끼니 단위 플래그를 따른다. 그룹 값도 bool만 허용한다.
        final isClosed = groupJson.containsKey('isClosed')
            ? _requiredBool(
                groupJson['isClosed'],
                'data[].meals[].menusByType[].isClosed',
              )
            : mealIsClosed;
        final sections = _requiredList(
          groupJson['sections'],
          'data[].meals[].menusByType[].sections',
        );
        final mealSections = <MealSection>[];

        for (final sectionValue in sections) {
          final sectionJson = _requiredMap(
            sectionValue,
            'data[].meals[].menusByType[].sections[]',
          );
          final sectionType = MealSectionType.fromApiKey(
            _requiredString(
              sectionJson['sectionType'],
              'data[].meals[].menusByType[].sections[].sectionType',
            ),
          );
          if (sectionType == null || sectionType == MealSectionType.salad) {
            continue;
          }
          // 휴무 그룹에는 휴무 문구(REGULAR)만 보여 주고 편의점·특식 코너는 숨긴다.
          if (isClosed &&
              (sectionType == MealSectionType.convenience ||
                  sectionType == MealSectionType.special)) {
            continue;
          }

          final calorie = sectionJson['calorie'];
          final sectionAllergens = _lenientAllergens(
            sectionJson['sectionAllergens'],
          );
          final menus = _requiredList(
            sectionJson['menus'],
            'data[].meals[].menusByType[].sections[].menus',
          );
          final menuItems = <MealMenuItem>[];
          for (final menuValue in menus) {
            final menuJson = _requiredMap(
              menuValue,
              'data[].meals[].menusByType[].sections[].menus[]',
            );
            // 명시적 null일 때만 섹션 알레르기 정보로 대체하고, 키 누락·비정상 값은
            // 정보 미제공(null)으로 유지한다.
            final usesSectionAllergens =
                menuJson.containsKey('allergens') &&
                menuJson['allergens'] == null;
            final allergens = usesSectionAllergens
                ? sectionAllergens
                : _lenientAllergens(menuJson['allergens']);
            menuItems.add(
              MealMenuItem(
                ko: _requiredString(
                  menuJson['ko'],
                  'data[].meals[].menusByType[].sections[].menus[].ko',
                ),
                en: _nullableString(
                  menuJson['en'],
                  'data[].meals[].menusByType[].sections[].menus[].en',
                ),
                allergens: allergens,
                isSectionAllergens:
                    usesSectionAllergens && sectionAllergens != null,
              ),
            );
          }

          if (menuItems.isEmpty) {
            continue;
          }
          mealSections.add(
            MealSection(
              type: sectionType,
              title: _nullableMealSectionTitle(sectionJson['sectionTitle']),
              menu: menuItems,
              kcal: calorie is num ? calorie.toInt() : null,
            ),
          );
        }

        if (mealSections.isEmpty) {
          continue;
        }

        switch (menuType) {
          case "KOREAN":
            cafeteriaMeals.add(
              KoreanMeal(sections: mealSections, isClosed: isClosed),
            );
          case "HALAL":
            cafeteriaMeals.add(
              HalalMeal(sections: mealSections, isClosed: isClosed),
            );
          default:
            cafeteriaMeals.add(
              Meal(sections: mealSections, isClosed: isClosed),
            );
        }
      }
    }
  }

  return weekMeal;
}

class WeekMeta {
  final DateTime startDate;
  final bool isCurrentWeek;
  final String? nextWeekStart;

  const WeekMeta({
    required this.startDate,
    required this.isCurrentWeek,
    required this.nextWeekStart,
  });
}

WeekMeta parseWeekMeta(String jsonStr) {
  final root = _requiredMap(jsonDecode(jsonStr), 'root');
  final weekJson = _requiredMap(root['week'], 'week');
  return WeekMeta(
    startDate: parseWeekStartDate(
      _requiredString(weekJson['startDate'], 'week.startDate'),
    ),
    isCurrentWeek: _requiredBool(
      weekJson['isCurrentWeek'],
      'week.isCurrentWeek',
    ),
    nextWeekStart: _nullableString(
      weekJson['nextWeekStart'],
      'week.nextWeekStart',
    ),
  );
}

/// API의 주 시작일은 KST 달력 기준 월요일을 YYYY-MM-DD로 표현한다.
/// 느슨한 DateTime.parse 허용값이 cache identity에 섞이지 않게 한다.
DateTime parseWeekStartDate(String value) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
    throw FormatException('week startDate must be YYYY-MM-DD.');
  }
  final date = DateTime.tryParse(value);
  if (date == null ||
      date.year.toString().padLeft(4, '0') != value.substring(0, 4) ||
      date.month.toString().padLeft(2, '0') != value.substring(5, 7) ||
      date.day.toString().padLeft(2, '0') != value.substring(8, 10) ||
      date.weekday != DateTime.monday) {
    throw FormatException('week startDate must be a Monday.');
  }
  return date;
}

Map<String, dynamic> _requiredMap(Object? value, String fieldName) {
  if (value is Map<String, dynamic>) {
    return value;
  }
  throw FormatException('$fieldName 필드는 object여야 합니다.');
}

List<dynamic> _requiredList(Object? value, String fieldName) {
  if (value is List<dynamic>) {
    return value;
  }
  throw FormatException('$fieldName 필드는 array여야 합니다.');
}

String _requiredString(Object? value, String fieldName) {
  if (value is String) {
    return value;
  }
  throw FormatException('$fieldName 필드는 string이어야 합니다.');
}

String? _nullableString(Object? value, String fieldName) {
  if (value == null) {
    return null;
  }
  if (value is String) {
    return value;
  }
  throw FormatException('$fieldName 필드는 string 또는 null이어야 합니다.');
}

MealSectionTitle? _nullableMealSectionTitle(Object? value) {
  if (value is! Map<String, dynamic>) {
    return null;
  }
  final ko = value['ko'];
  if (ko is! String || ko.trim().isEmpty) {
    return null;
  }
  final en = value['en'];
  return MealSectionTitle(
    ko: ko.trim(),
    en: en is String && en.trim().isNotEmpty ? en.trim() : null,
  );
}

bool _requiredBool(Object? value, String fieldName) {
  if (value is bool) {
    return value;
  }
  throw FormatException('$fieldName 필드는 boolean이어야 합니다.');
}

// 알레르기 값이 잘못돼도 한 주 식단 전체를 버리지 않도록 정보 미제공으로 본다.
// 앱이 아직 모르는 19 초과 번호는 건너뛰어 기존 1~19 경고를 유지한다.
Set<int>? _lenientAllergens(Object? value) {
  if (value is! List) return null;
  final ids = <int>{};
  for (final element in value) {
    if (element is! int || element < minAllergenId) return null;
    if (element > maxAllergenId) continue;
    ids.add(element);
  }
  return Set.unmodifiable(ids);
}

class MealMenuItem {
  final String ko;
  final String? en;

  /// 알레르기 번호(1~19). 빈 집합은 알레르기 없음, null은 정보 미제공이다.
  final Set<int>? allergens;

  /// [allergens]가 개별 메뉴가 아니라 섹션 공통 목록에서 대체되었는지 여부.
  final bool isSectionAllergens;

  const MealMenuItem({
    required this.ko,
    this.en,
    this.allergens,
    this.isSectionAllergens = false,
  });

  String textFor(String languageCode) =>
      _localizedTextFor(ko, en, languageCode);
}

enum MealSectionType {
  regular('REGULAR'),
  salad('SALAD'),
  convenience('CONVENIENCE'),
  special('SPECIAL');

  final String apiKey;
  const MealSectionType(this.apiKey);

  static MealSectionType? fromApiKey(String key) {
    for (final type in values) {
      if (type.apiKey == key) return type;
    }
    return null;
  }
}

class MealSectionTitle {
  final String ko;
  final String? en;

  const MealSectionTitle({required this.ko, this.en});

  String textFor(String languageCode) =>
      _localizedTextFor(ko, en, languageCode);
}

String _localizedTextFor(String ko, String? en, String languageCode) {
  if (languageCode == 'en' && en != null && en.isNotEmpty) {
    return en;
  }
  return ko;
}

class MealSection {
  final MealSectionType type;
  final MealSectionTitle? title;
  final List<MealMenuItem> menu;
  final int? kcal;

  const MealSection({
    required this.type,
    required this.menu,
    this.title,
    this.kcal,
  });

  String? titleFor(
    String languageCode, {
    required String convenienceLabel,
    required String specialLabel,
  }) {
    final sectionTitle = title;
    if (sectionTitle != null) {
      return sectionTitle.textFor(languageCode);
    }
    return switch (type) {
      MealSectionType.regular || MealSectionType.salad => null,
      MealSectionType.convenience => convenienceLabel,
      MealSectionType.special => specialLabel,
    };
  }
}

class Meal {
  final List<MealSection> sections;

  /// 서버가 해당 식당·날짜·끼니의 이 메뉴 그룹(한식·할랄)을 휴무로 판정했는지
  /// 여부. 그룹 플래그가 없으면 끼니 단위 플래그를 따른다. 이때 메뉴에는
  /// 휴무 문구가 들어 있으므로 운영시간 등 정상 운영 정보를 표시하지 않는다.
  final bool isClosed;

  const Meal({required this.sections, this.isClosed = false});

  factory Meal.regular({
    required List<MealMenuItem> menu,
    int? kcal,
    MealSectionTitle? title,
  }) {
    return Meal(
      sections: [
        MealSection(
          type: MealSectionType.regular,
          title: title,
          menu: menu,
          kcal: kcal,
        ),
      ],
    );
  }

  List<String> localizedMenu(String languageCode) {
    return sections
        .expand((section) => section.menu)
        .map((item) => item.textFor(languageCode))
        .toList(growable: false);
  }

  int? get kcal {
    final regularSections = sections
        .where((section) => section.type == MealSectionType.regular)
        .toList(growable: false);
    return regularSections.length == 1 ? regularSections.single.kcal : null;
  }
}

class KoreanMeal extends Meal {
  const KoreanMeal({required super.sections, super.isClosed});
}

class HalalMeal extends Meal {
  const HalalMeal({required super.sections, super.isClosed});
}

enum Cafeteria {
  dormitory('DORMITORY'),
  student('STUDENT'),
  faculty('FACULTY');

  final String apiKey;
  const Cafeteria(this.apiKey);

  static Cafeteria fromApiKey(String key) => values.firstWhere(
    (e) => e.apiKey == key,
    orElse: () => throw FormatException('알 수 없는 cafeteria: $key'),
  );
}

class CafeteriaMeal {
  final List<List<Meal>> _cafeterias;

  CafeteriaMeal._(this._cafeterias)
    : assert(_cafeterias.length == Cafeteria.values.length);

  factory CafeteriaMeal.empty() =>
      CafeteriaMeal._(List.generate(Cafeteria.values.length, (_) => <Meal>[]));

  List<Meal> operator [](Cafeteria c) => _cafeterias[c.index];
  List<Meal> fromCafeteria(Cafeteria c) => _cafeterias[c.index];
}

enum MealOfDay {
  breakfast('BREAKFAST'),
  lunch('LUNCH'),
  dinner('DINNER');

  final String apiKey;
  const MealOfDay(this.apiKey);

  MealOfDay get next => values[(index + 1) % values.length];

  static MealOfDay fromApiKey(String key) => values.firstWhere(
    (e) => e.apiKey == key,
    orElse: () => throw FormatException('알 수 없는 mealType: $key'),
  );
}

class DayMeal {
  final List<CafeteriaMeal> _meals;

  DayMeal._(this._meals) : assert(_meals.length == MealOfDay.values.length);

  factory DayMeal.empty() => DayMeal._(
    List.generate(MealOfDay.values.length, (_) => CafeteriaMeal.empty()),
  );

  CafeteriaMeal operator [](MealOfDay m) => _meals[m.index];
  CafeteriaMeal fromMealOfDay(MealOfDay m) => _meals[m.index];
}

enum DayOfWeek {
  mon('MON'),
  tue('TUE'),
  wed('WED'),
  thu('THU'),
  fri('FRI'),
  sat('SAT'),
  sun('SUN');

  final String apiKey;
  const DayOfWeek(this.apiKey);

  DayOfWeek get next => values[(index + 1) % values.length];

  static DayOfWeek fromApiKey(String key) => values.firstWhere(
    (e) => e.apiKey == key,
    orElse: () => throw FormatException('알 수 없는 dayOfWeek: $key'),
  );
}

class WeekMeal {
  final List<DayMeal> _days;

  WeekMeal._(this._days) : assert(_days.length == DayOfWeek.values.length);

  factory WeekMeal.empty() => WeekMeal._(
    List.generate(DayOfWeek.values.length, (_) => DayMeal.empty()),
  );

  DayMeal operator [](DayOfWeek d) => _days[d.index];
  DayMeal fromDayOfWeek(DayOfWeek d) => _days[d.index];
}
