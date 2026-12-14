import XCTest
import SwiftUI

final class BapUWidgetTests: XCTestCase {
  func test위젯은앱의화면모드를따르고시스템선택시덮어쓰지않는다() throws {
    let suiteName = "BapUWidgetThemeTests.\(UUID().uuidString)"
    let preferences = try XCTUnwrap(UserDefaults(suiteName: suiteName))
    defer { preferences.removePersistentDomain(forName: suiteName) }

    XCTAssertNil(savedWidgetColorScheme(in: preferences))
    for (mode, expected) in [("light", ColorScheme.light), ("dark", ColorScheme.dark)] {
      preferences.set(mode, forKey: "settings_theme_mode")
      XCTAssertEqual(savedWidgetColorScheme(in: preferences), expected)
    }
    preferences.set("system", forKey: "settings_theme_mode")
    XCTAssertNil(savedWidgetColorScheme(in: preferences))
    preferences.set("invalid", forKey: "settings_theme_mode")
    XCTAssertNil(savedWidgetColorScheme(in: preferences))
  }

  func test메뉴단축은앞과중간의짝이맞는괄호를유지한다() {
    let cases: [(String, String)] = [
      ("규동(소고기덮밥) (소불고기, 계란, 쯔유, 양파, 대파)", "규동(소고기덮밥)"),
      ("후리가케김가루밥 (꼬지어묵,우동면,쯔유,대파)", "후리가케김가루밥"),
      ("일품)돈까스", "돈까스"),
      ("일품) 규동(소고기덮밥) (소불고기, 계란)", "규동(소고기덮밥)"),
      ("(특선)비빔밥 (나물, 고추장)", "(특선)비빔밥"),
      ("(특선) 규동(소고기덮밥) (소불고기)", "(특선) 규동(소고기덮밥)"),
      ("돈까스 (국내산) & 샐러드", "돈까스 (국내산) & 샐러드"),
      ("돈까스(국내산)&샐러드", "돈까스(국내산)&샐러드"),
      ("  (자율배식)  ", "(자율배식)"),
      ("일품) (국내산)", "일품)"),
      ("   ", ""),
    ]
    for (input, expected) in cases {
      XCTAssertEqual(formatWidgetMenuItem(input), expected)
    }
  }

  private var cacheDirectory: URL!

  override func setUpWithError() throws {
    cacheDirectory = FileManager.default.temporaryDirectory
      .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(
      at: cacheDirectory,
      withIntermediateDirectories: true
    )
  }

  override func tearDownWithError() throws {
    try? FileManager.default.removeItem(at: cacheDirectory)
  }

  func testParsesCurrentDormitoryMealAndOperatingStatus() throws {
    let date = try kstDate(year: 2026, month: 8, day: 3, hour: 12, minute: 0)
    try writeInfoCache()
    try writeMealCache(modifiedAt: date)

    let snapshot = WidgetCacheReader(
      containerURL: cacheDirectory,
      languageCode: "ko"
    ).snapshot(at: date)

    XCTAssertEqual(snapshot.selection, .dormKorean)
    XCTAssertEqual(snapshot.meal, .lunch)
    XCTAssertEqual(snapshot.menu, ["쌀밥", "된장찌개"])
    XCTAssertEqual(snapshot.status, .open)
  }

  func testStaleMealCacheReturnsEmptyMenu() throws {
    let date = try kstDate(year: 2026, month: 8, day: 10, hour: 12, minute: 0)
    let previousWeek = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: -7, to: date))
    try writeInfoCache()
    try writeMealCache(modifiedAt: previousWeek)

    let snapshot = WidgetCacheReader(
      containerURL: cacheDirectory,
      languageCode: "ko"
    ).snapshot(at: date)

    XCTAssertEqual(snapshot.meal, .lunch)
    XCTAssertTrue(snapshot.menu.isEmpty)
  }

  func testReadsEachConfiguredCafeteriaMenu() throws {
    let date = try kstDate(year: 2026, month: 8, day: 3, hour: 12, minute: 0)
    try writeInfoCache()
    try writeMealCache(modifiedAt: date)
    let reader = WidgetCacheReader(containerURL: cacheDirectory, languageCode: "ko")

    XCTAssertEqual(
      reader.snapshot(at: date, selection: .dormKorean).menu,
      ["쌀밥", "된장찌개"]
    )
    XCTAssertEqual(
      reader.snapshot(at: date, selection: .dormHalal).menu,
      ["할랄라이스", "치킨커리"]
    )
    XCTAssertEqual(
      reader.snapshot(at: date, selection: .student).menu,
      ["학생덮밥"]
    )
    XCTAssertEqual(
      reader.snapshot(at: date, selection: .faculty).menu,
      ["교직원백반"]
    )
  }

  func testEnglishMenuFallsBackToKorean() throws {
    let date = try kstDate(year: 2026, month: 8, day: 3, hour: 12, minute: 0)
    try writeInfoCache()
    try writeMealCache(modifiedAt: date)

    let snapshot = WidgetCacheReader(
      containerURL: cacheDirectory,
      languageCode: "en"
    ).snapshot(at: date, selection: .dormKorean)

    XCTAssertEqual(snapshot.menu, ["Rice", "된장찌개"])
  }

  func testMenuNormalizationSkipsEmptyDuplicateGroup() throws {
    let date = try kstDate(year: 2026, month: 8, day: 3, hour: 12, minute: 0)
    try writeInfoCache()
    try writeMealCache(
      modifiedAt: date,
      dormMenusByTypeJSON: #"""
      [
        {
          "menuType": "KOREAN",
          "sections": [{"sectionType": "REGULAR", "menus": [
            {"ko": "  ", "en": "\n"}
          ]}]
        },
        {
          "menuType": "KOREAN",
          "sections": [{"sectionType": "REGULAR", "menus": [
            {"ko": "  쌀밥  ", "en": "   "},
            {"ko": "  된장찌개\n", "en": "  Soybean stew  "}
          ]}]
        }
      ]
      """#
    )

    let korean = WidgetCacheReader(
      containerURL: cacheDirectory,
      languageCode: "ko"
    ).snapshot(at: date)
    let english = WidgetCacheReader(
      containerURL: cacheDirectory,
      languageCode: "en-US"
    ).snapshot(at: date)

    XCTAssertEqual(korean.menu, ["쌀밥", "된장찌개"])
    XCTAssertEqual(english.menu, ["쌀밥", "Soybean stew"])
  }

  func testConfiguredSelectionSurvivesMissingInfoCache() throws {
    let date = try kstDate(year: 2026, month: 8, day: 3, hour: 12, minute: 0)

    let snapshot = WidgetCacheReader(
      containerURL: cacheDirectory,
      languageCode: "ko"
    ).snapshot(at: date, selection: .faculty)

    XCTAssertEqual(snapshot.selection, .faculty)
    XCTAssertEqual(snapshot.meal, .lunch)
    XCTAssertTrue(snapshot.menu.isEmpty)
    XCTAssertEqual(snapshot.status, .unavailable)
  }

  func testDormHalalUsesDormitoryOperatingHours() throws {
    let date = try kstDate(year: 2026, month: 8, day: 3, hour: 12, minute: 0)
    try writeInfoCache()
    try writeMealCache(modifiedAt: date)

    let snapshot = WidgetCacheReader(
      containerURL: cacheDirectory,
      languageCode: "ko"
    ).snapshot(at: date, selection: .dormHalal)

    XCTAssertEqual(snapshot.selection, .dormHalal)
    XCTAssertEqual(snapshot.status, .open)
  }

  func test저장된언어가없으면시스템언어를쓰고잘못된값은실패한다() throws {
    let suiteName = "BapUWidgetTests.\(UUID().uuidString)"
    let preferences = try XCTUnwrap(UserDefaults(suiteName: suiteName))
    defer { preferences.removePersistentDomain(forName: suiteName) }
    XCTAssertThrowsError(try savedWidgetLanguageCode(in: nil))
    for (languages, expected) in [
      (["en-US", "ko-KR"], "en"),
      (["ja-JP", "ko-KR", "en-US"], "ko"),
      (["ja-JP", "en-GB", "ko-KR"], "en"),
      (["ja-JP"], "en"),
      ([], "en"),
    ] {
      XCTAssertEqual(
        try savedWidgetLanguageCode(in: preferences, preferredLanguages: languages), expected
      )
    }
    XCTAssertNil(preferences.object(forKey: "settings_locale"))
    preferences.set(123, forKey: "settings_locale")
    XCTAssertThrowsError(try savedWidgetLanguageCode(in: preferences))
    preferences.set("ja", forKey: "settings_locale")
    XCTAssertThrowsError(try savedWidgetLanguageCode(in: preferences))
    preferences.set("en", forKey: "settings_locale")
    XCTAssertEqual(
      try savedWidgetLanguageCode(in: preferences, preferredLanguages: ["ko-KR"]), "en"
    )
    preferences.set("ko", forKey: "settings_locale")
    XCTAssertEqual(try savedWidgetLanguageCode(in: preferences), "ko")
  }

  func testIntentRawValueMappingAndFallback() {
    XCTAssertEqual(WidgetMenuSelection(intentRawValue: 1), .dormKorean)
    XCTAssertEqual(WidgetMenuSelection(intentRawValue: 2), .dormHalal)
    XCTAssertEqual(WidgetMenuSelection(intentRawValue: 3), .student)
    XCTAssertEqual(WidgetMenuSelection(intentRawValue: 4), .faculty)
    XCTAssertEqual(WidgetMenuSelection(intentRawValue: nil), .dormKorean)
    XCTAssertEqual(WidgetMenuSelection(intentRawValue: 999), .dormKorean)
  }

  func test타임라인은선택식당경계와공통끼니전환및자정을유지한다() throws {
    let date = try kstDate(year: 2026, month: 8, day: 3, hour: 8, minute: 0)
    try writeInfoCache()

    let reader = WidgetCacheReader(containerURL: cacheDirectory, languageCode: "ko")
    let dormMinutes = reader.timelineDates(after: date, selection: .dormKorean).map(kstMinuteOfDay)
    XCTAssertEqual(
      dormMinutes,
      [500, 530, 560, 561, 690, 780, 810, 811, 1050, 1130, 1160, 0]
    )
    XCTAssertEqual(
      reader.timelineDates(after: date, selection: .dormHalal).map(kstMinuteOfDay),
      dormMinutes
    )
    XCTAssertEqual(
      reader.timelineDates(after: date, selection: .student).map(kstMinuteOfDay),
      [561, 660, 780, 810, 811, 0]
    )
    XCTAssertEqual(
      reader.timelineDates(after: date, selection: .faculty).map(kstMinuteOfDay),
      [561, 690, 780, 810, 811, 0]
    )
    // 주말에 선택 식당이 미운영이어도 전역 끼니와 날짜 전환은 필요하다.
    let sunday = try kstDate(year: 2026, month: 8, day: 9, hour: 8, minute: 0)
    XCTAssertEqual(
      reader.timelineDates(after: sunday, selection: .student).map(kstMinuteOfDay),
      [561, 811, 0]
    )
  }

  func testClosingSoonStartsAtExactBoundaryAndEndsAtClosingTime() throws {
    try writeInfoCache()
    try writeMealCache(
      modifiedAt: try kstDate(year: 2026, month: 8, day: 3, hour: 12, minute: 59)
    )
    let reader = WidgetCacheReader(containerURL: cacheDirectory, languageCode: "ko")

    XCTAssertEqual(
      reader.snapshot(
        at: try kstDate(year: 2026, month: 8, day: 3, hour: 12, minute: 59)
      ).status,
      .open
    )
    XCTAssertEqual(
      reader.snapshot(
        at: try kstDate(year: 2026, month: 8, day: 3, hour: 13, minute: 0)
      ).status,
      .closingSoon(endMinutes: 13 * 60 + 30)
    )
    XCTAssertEqual(
      reader.snapshot(
        at: try kstDate(year: 2026, month: 8, day: 3, hour: 13, minute: 30)
      ).status,
      .closed
    )
  }

  func testClosedMealShowsClosedStatusInsteadOfOperatingHours() throws {
    let lunchTime = try kstDate(year: 2026, month: 8, day: 3, hour: 12, minute: 0)
    try writeInfoCache()
    // 파서가 만드는 휴무 끼니처럼 한식·할랄 모두 휴무 문구만 담는다.
    let closedGroups = #"""
    [
      {"menuType": "KOREAN", "sections": [{"sectionType": "REGULAR", "menus": [
        {"ko": "한글날", "en": "Hangul Day"}
      ]}]},
      {"menuType": "HALAL", "sections": [{"sectionType": "REGULAR", "menus": [
        {"ko": "한글날", "en": "Hangul Day"}
      ]}]}
    ]
    """#
    try writeMealCache(
      modifiedAt: lunchTime,
      dormMenusByTypeJSON: closedGroups,
      dormIsClosed: true
    )
    let reader = WidgetCacheReader(containerURL: cacheDirectory, languageCode: "ko")

    // 그룹 isClosed가 없는 이전 데이터는 끼니 단위 값을 따르므로 둘 다 운영 종료다.
    XCTAssertEqual(reader.snapshot(at: lunchTime, selection: .dormKorean).status, .closed)
    XCTAssertEqual(reader.snapshot(at: lunchTime, selection: .dormHalal).status, .closed)
    // 휴무 문구는 일반 메뉴처럼 그대로 읽는다.
    XCTAssertEqual(reader.snapshot(at: lunchTime, selection: .dormKorean).menu, ["한글날"])
    XCTAssertEqual(reader.snapshot(at: lunchTime, selection: .dormHalal).menu, ["한글날"])
    // 다른 식당은 영향을 받지 않는다.
    XCTAssertNotEqual(reader.snapshot(at: lunchTime, selection: .student).status, .closed)
  }

  func testMealNotClosedKeepsOperatingHoursStatus() throws {
    let lunchTime = try kstDate(year: 2026, month: 8, day: 3, hour: 12, minute: 0)
    try writeInfoCache()
    try writeMealCache(modifiedAt: lunchTime, dormIsClosed: false)

    XCTAssertEqual(
      WidgetCacheReader(containerURL: cacheDirectory, languageCode: "ko")
        .snapshot(at: lunchTime, selection: .dormKorean).status,
      .open
    )
  }

  func test할랄그룹만휴무면할랄만운영종료로표시한다() throws {
    let lunchTime = try kstDate(year: 2026, month: 8, day: 3, hour: 12, minute: 0)
    try writeInfoCache()
    // 파서 출력처럼 끼니 단위 isClosed는 모든 그룹이 휴무일 때만 true다.
    try writeMealCache(
      modifiedAt: lunchTime,
      dormMenusByTypeJSON: "[" + [
        groupJSON("KOREAN", menus: ["쌀밥", "된장찌개"], isClosed: false),
        groupJSON("HALAL", menus: ["한글날"], isClosed: true),
      ].joined(separator: ",") + "]",
      dormIsClosed: false
    )
    let reader = WidgetCacheReader(containerURL: cacheDirectory, languageCode: "ko")

    XCTAssertEqual(reader.snapshot(at: lunchTime, selection: .dormKorean).status, .open)
    XCTAssertEqual(reader.snapshot(at: lunchTime, selection: .dormKorean).menu, ["쌀밥", "된장찌개"])
    XCTAssertEqual(reader.snapshot(at: lunchTime, selection: .dormHalal).status, .closed)
    XCTAssertEqual(reader.snapshot(at: lunchTime, selection: .dormHalal).menu, ["한글날"])
  }

  func test한식그룹만휴무면한식만운영종료로표시한다() throws {
    let lunchTime = try kstDate(year: 2026, month: 8, day: 3, hour: 12, minute: 0)
    try writeInfoCache()
    try writeMealCache(
      modifiedAt: lunchTime,
      dormMenusByTypeJSON: "[" + [
        groupJSON("KOREAN", menus: ["한글날"], isClosed: true),
        groupJSON("HALAL", menus: ["할랄라이스", "치킨커리"], isClosed: false),
      ].joined(separator: ",") + "]",
      dormIsClosed: false
    )
    let reader = WidgetCacheReader(containerURL: cacheDirectory, languageCode: "ko")

    XCTAssertEqual(reader.snapshot(at: lunchTime, selection: .dormKorean).status, .closed)
    XCTAssertEqual(reader.snapshot(at: lunchTime, selection: .dormKorean).menu, ["한글날"])
    XCTAssertEqual(reader.snapshot(at: lunchTime, selection: .dormHalal).status, .open)
    XCTAssertEqual(reader.snapshot(at: lunchTime, selection: .dormHalal).menu, ["할랄라이스", "치킨커리"])
  }

  func test그룹값이없으면끼니단위휴무를따르고있으면그룹값이우선한다() throws {
    let lunchTime = try kstDate(year: 2026, month: 8, day: 3, hour: 12, minute: 0)
    try writeInfoCache()
    // 한식 그룹은 명시적으로 열림, 할랄 그룹은 키를 생략한 이전 형식이다.
    try writeMealCache(
      modifiedAt: lunchTime,
      dormMenusByTypeJSON: "[" + [
        groupJSON("KOREAN", menus: ["쌀밥"], isClosed: false),
        groupJSON("HALAL", menus: ["한글날"], isClosed: nil),
      ].joined(separator: ",") + "]",
      dormIsClosed: true
    )
    let reader = WidgetCacheReader(containerURL: cacheDirectory, languageCode: "ko")

    XCTAssertEqual(reader.snapshot(at: lunchTime, selection: .dormKorean).status, .open)
    XCTAssertEqual(reader.snapshot(at: lunchTime, selection: .dormHalal).status, .closed)
  }

  func test학생식당과교직원식당은한식그룹값을따른다() throws {
    let lunchTime = try kstDate(year: 2026, month: 8, day: 3, hour: 12, minute: 0)
    try writeInfoCache()
    // 학생식당은 파서 출력처럼 그룹과 끼니 단위가 같고, 교직원식당은 그룹 값이 우선함을 확인한다.
    try writeMealCache(
      modifiedAt: lunchTime,
      studentMenusByTypeJSON: "[" + groupJSON("KOREAN", menus: ["한글날"], isClosed: true) + "]",
      studentIsClosed: true,
      facultyMenusByTypeJSON: "[" + groupJSON("KOREAN", menus: ["교직원백반"], isClosed: false) + "]",
      facultyIsClosed: true
    )
    let reader = WidgetCacheReader(containerURL: cacheDirectory, languageCode: "ko")

    XCTAssertEqual(reader.snapshot(at: lunchTime, selection: .student).status, .closed)
    XCTAssertEqual(reader.snapshot(at: lunchTime, selection: .faculty).status, .open)
    // 기숙사는 영향을 받지 않는다.
    XCTAssertEqual(reader.snapshot(at: lunchTime, selection: .dormKorean).status, .open)
    XCTAssertEqual(reader.snapshot(at: lunchTime, selection: .dormHalal).status, .open)
  }

  func test그룹의isClosed가boolean이아니면캐시를읽지않는다() throws {
    let lunchTime = try kstDate(year: 2026, month: 8, day: 3, hour: 12, minute: 0)
    try writeInfoCache()
    try writeMealCache(
      modifiedAt: lunchTime,
      dormMenusByTypeJSON: #"""
      [{"menuType": "KOREAN", "isClosed": "true", "sections": [
        {"sectionType": "REGULAR", "menus": [{"ko": "한글날", "en": null}]}
      ]}]
      """#
    )

    // 디코딩이 실패하면 캐시 전체를 무시하므로 휴무로 오인하지 않고 운영시간 상태를 쓴다.
    let snapshot = WidgetCacheReader(containerURL: cacheDirectory, languageCode: "ko")
      .snapshot(at: lunchTime, selection: .dormKorean)
    XCTAssertTrue(snapshot.menu.isEmpty)
    XCTAssertEqual(snapshot.status, .open)
  }

  func testMondayUsesSundayPrefetchedNextWeekCache() throws {
    let sunday = try kstDate(year: 2026, month: 8, day: 9, hour: 20, minute: 0)
    let monday = try kstDate(year: 2026, month: 8, day: 10, hour: 12, minute: 0)
    try writeInfoCache()
    try writeMealCache(modifiedAt: sunday)
    try writeMealCache(
      fileName: "meal-next.json",
      weekStart: "2026-08-10",
      modifiedAt: sunday
    )

    let snapshot = WidgetCacheReader(containerURL: cacheDirectory, languageCode: "ko").snapshot(at: monday)

    XCTAssertEqual(snapshot.meal, .lunch)
    XCTAssertEqual(snapshot.menu, ["쌀밥", "된장찌개"])
  }

  func testCanonicalMealCacheWinsWhenBothFilesMatchMonday() throws {
    let date = try kstDate(year: 2026, month: 8, day: 10, hour: 12, minute: 0)
    try writeInfoCache()
    try writeMealCache(weekStart: "2026-08-10", modifiedAt: date, menuName: "canonical")
    try writeMealCache(
      fileName: "meal-next.json",
      weekStart: "2026-08-10",
      modifiedAt: date,
      menuName: "prefetched"
    )

    XCTAssertEqual(
      WidgetCacheReader(containerURL: cacheDirectory, languageCode: "ko").snapshot(at: date).menu.first,
      "canonical"
    )
  }

  func testCorruptCanonicalMealCacheFallsBackToMatchingNextCache() throws {
    let date = try kstDate(year: 2026, month: 8, day: 10, hour: 12, minute: 0)
    try writeInfoCache()
    try #"{"week":{"startDate":"2026-08-10"},"data":"broken"}"#.write(
      to: cacheDirectory.appendingPathComponent("meal.json"),
      atomically: true,
      encoding: .utf8
    )
    try writeMealCache(
      fileName: "meal-next.json",
      weekStart: "2026-08-10",
      modifiedAt: date
    )

    XCTAssertEqual(
      WidgetCacheReader(containerURL: cacheDirectory, languageCode: "ko").snapshot(at: date).menu.first,
      "쌀밥"
    )
  }

  private func writeInfoCache() throws {
    let json = #"""
    {
      "operatingHours": {
        "weekday": {
          "dormitory": {
            "breakfast": {"start": "08:20", "end": "09:20"},
            "lunch": {"start": "11:30", "end": "13:30"},
            "dinner": {"start": "17:30", "end": "19:20"}
          },
          "student": {
            "lunch": {"start": "11:00", "end": "13:30"}
          },
          "faculty": {
            "lunch": {"start": "11:30", "end": "13:30"}
          }
        },
        "weekend": {
          "dormitory": {
            "breakfast": {"start": "08:20", "end": "09:20"},
            "lunch": {"start": "11:30", "end": "13:30"},
            "dinner": {"start": "17:30", "end": "19:00"}
          }
        }
      }
    }
    """#
    try json.write(
      to: cacheDirectory.appendingPathComponent("info.json"),
      atomically: true,
      encoding: .utf8
    )
  }

  private func writeMealCache(
    fileName: String = "meal.json",
    weekStart: String = "2026-08-03",
    modifiedAt: Date,
    menuName: String = "쌀밥",
    dormMenusByTypeJSON: String? = nil,
    dormIsClosed: Bool? = nil,
    studentMenusByTypeJSON: String? = nil,
    studentIsClosed: Bool? = nil,
    facultyMenusByTypeJSON: String? = nil,
    facultyIsClosed: Bool? = nil
  ) throws {
    let dormClosedField = dormIsClosed.map { #""isClosed": \#($0),"# } ?? ""
    let studentClosedField = studentIsClosed.map { #""isClosed": \#($0),"# } ?? ""
    let facultyClosedField = facultyIsClosed.map { #""isClosed": \#($0),"# } ?? ""
    let defaultStudentGroups = #"""
    [{
      "menuType": "KOREAN",
      "sections": [{"sectionType": "REGULAR", "menus": [
        {"ko": "학생덮밥", "en": "Student Rice Bowl"}
      ]}]
    }]
    """#
    let defaultFacultyGroups = #"""
    [{
      "menuType": "KOREAN",
      "sections": [{"sectionType": "REGULAR", "menus": [
        {"ko": "교직원백반", "en": "Faculty Set Menu"}
      ]}]
    }]
    """#
    let studentGroups = studentMenusByTypeJSON ?? defaultStudentGroups
    let facultyGroups = facultyMenusByTypeJSON ?? defaultFacultyGroups
    let defaultDormGroups = #"""
    [
      {
        "menuType": "KOREAN",
        "sections": [
          {"sectionType": "REGULAR", "menus": [
            {"ko": "\#(menuName)", "en": "Rice"},
            {"ko": "된장찌개", "en": null}
          ]},
          {"sectionType": "SALAD", "menus": [
            {"ko": "샐러드", "en": "Salad"}
          ]}
        ]
      },
      {
        "menuType": "HALAL",
        "sections": [{"sectionType": "REGULAR", "menus": [
          {"ko": "할랄라이스", "en": "Halal Rice"},
          {"ko": "치킨커리", "en": "Chicken Curry"}
        ]}]
      }
    ]
    """#
    let dormGroups = dormMenusByTypeJSON ?? defaultDormGroups
    let json = #"""
    {
      "week": {"startDate": "\#(weekStart)"},
      "data": [
        {
          "cafeteria": "DORMITORY",
          "meals": [{
            "dayOfWeek": "MON",
            "timeType": "LUNCH",
            \#(dormClosedField)
            "menusByType": \#(dormGroups)
          }]
        },
        {
          "cafeteria": "STUDENT",
          "meals": [{
            "dayOfWeek": "MON",
            "timeType": "LUNCH",
            \#(studentClosedField)
            "menusByType": \#(studentGroups)
          }]
        },
        {
          "cafeteria": "FACULTY",
          "meals": [{
            "dayOfWeek": "MON",
            "timeType": "LUNCH",
            \#(facultyClosedField)
            "menusByType": \#(facultyGroups)
          }]
        }
      ]
    }
    """#
    let url = cacheDirectory.appendingPathComponent(fileName)
    try json.write(to: url, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes(
      [.modificationDate: modifiedAt],
      ofItemAtPath: url.path
    )
  }

  // 테스트용 메뉴 그룹 JSON. isClosed가 nil이면 키를 생략한다.
  private func groupJSON(_ menuType: String, menus: [String], isClosed: Bool?) -> String {
    let closedField = isClosed.map { #""isClosed": \#($0),"# } ?? ""
    let items = menus.map { #"{"ko": "\#($0)", "en": null}"# }.joined(separator: ",")
    return #"""
    {"menuType": "\#(menuType)", \#(closedField) "sections": [{"sectionType": "REGULAR", "menus": [\#(items)]}]}
    """#
  }

  private func kstDate(
    year: Int,
    month: Int,
    day: Int,
    hour: Int,
    minute: Int
  ) throws -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Seoul"))
    return try XCTUnwrap(calendar.date(from: DateComponents(
      year: year,
      month: month,
      day: day,
      hour: hour,
      minute: minute
    )))
  }

  private func kstMinuteOfDay(_ date: Date) -> Int {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
    return calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
  }
}
