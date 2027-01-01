import SwiftUI
import WidgetKit

func savedWidgetColorScheme(in preferences: UserDefaults?) -> ColorScheme? {
  switch preferences?.string(forKey: "settings_theme_mode") {
  case "light": return .light
  case "dark": return .dark
  default: return nil
  }
}

#if !BAPU_WIDGET_TESTS
import AppIntents
#endif

enum WidgetLanguageError: Error {
  case appGroupUnavailable
  case preferencesUnavailable
  case savedLanguageMissingOrInvalid
}

func savedWidgetLanguageCode(
  in preferences: UserDefaults?,
  preferredLanguages: [String] = Locale.preferredLanguages
) throws -> String {
  guard let preferences else { throw WidgetLanguageError.preferencesUnavailable }
  guard let saved = preferences.object(forKey: "settings_locale") else {
    // 업데이트 후 첫 앱 실행 전에도 위젯을 갱신하되 임시 언어는 저장하지 않는다.
    return preferredLanguages.lazy
      .compactMap { Locale(identifier: $0).language.languageCode?.identifier }
      .first { $0 == "ko" || $0 == "en" } ?? "en"
  }
  guard let code = saved as? String,
        code == "ko" || code == "en"
  else { throw WidgetLanguageError.savedLanguageMissingOrInvalid }
  return code
}

private enum WidgetContract {
  static let kind = "BapUWidget"
  static let mealCacheFile = "meal.json"
  static let nextMealCacheFile = "meal-next.json"
  static let infoCacheFile = "info.json"
  static let closingSoonMinutes = 30

  // 앱과 위젯이 같은 App Group 설정 원본을 읽는다.
  static func loadLanguageCode() throws -> String {
    guard let group = appGroupIdentifier, !group.isEmpty
    else { throw WidgetLanguageError.appGroupUnavailable }
    return try savedWidgetLanguageCode(in: UserDefaults(suiteName: group))
  }

  static let kst: TimeZone = TimeZone(identifier: "Asia/Seoul")!

  static var appGroupIdentifier: String? {
    Bundle.main.object(forInfoDictionaryKey: "BAPU_APP_GROUP_IDENTIFIER") as? String
  }
}

enum WidgetMealOfDay: String, CaseIterable {
  case breakfast = "BREAKFAST"
  case lunch = "LUNCH"
  case dinner = "DINNER"

  func localizedName(languageCode: String) -> String {
    let korean = languageCode == "ko"
    switch self {
    case .breakfast: return korean ? "조식" : "Breakfast"
    case .lunch: return korean ? "중식" : "Lunch"
    case .dinner: return korean ? "석식" : "Dinner"
    }
  }
}

enum WidgetMenuSelection: String, Equatable, CaseIterable {
  case dormKorean
  case dormHalal
  case student
  case faculty

  init(intentRawValue: Int?) {
    switch intentRawValue {
    case 2: self = .dormHalal
    case 3: self = .student
    case 4: self = .faculty
    default: self = .dormKorean
    }
  }

  var apiCafeteria: String {
    switch self {
    case .dormKorean, .dormHalal: return "DORMITORY"
    case .student: return "STUDENT"
    case .faculty: return "FACULTY"
    }
  }

  var apiMenuType: String {
    self == .dormHalal ? "HALAL" : "KOREAN"
  }

  func localizedCafeteriaName(languageCode: String) -> String {
    let korean = languageCode == "ko"
    switch self {
    case .dormKorean, .dormHalal: return korean ? "기숙사식당" : "Dormitory Cafeteria"
    case .student: return korean ? "학생식당" : "Student Cafeteria"
    case .faculty: return korean ? "교직원식당" : "Faculty Cafeteria"
    }
  }

  func localizedFoodTypeName(languageCode: String) -> String? {
    let korean = languageCode == "ko"
    switch self {
    case .dormKorean: return korean ? "한식" : "Korean"
    case .dormHalal: return korean ? "할랄" : "Halal"
    case .student, .faculty: return nil
    }
  }
}

private struct LocalizedMenu: Decodable {
  let ko: String
  let en: String?

  func localizedName(for languageCode: String) -> String? {
    let koreanName = ko.trimmingCharacters(in: .whitespacesAndNewlines)
    let englishName = en?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let localized = languageCode.hasPrefix("en") && !englishName.isEmpty
      ? englishName
      : koreanName
    return localized.isEmpty ? nil : localized
  }
}

private struct MealResponse: Decodable {
  let week: WeekResponse
  let data: [CafeteriaResponse]
}

private struct WeekResponse: Decodable {
  let startDate: String
}

private struct CafeteriaResponse: Decodable {
  let cafeteria: String
  let meals: [MealResponseItem]
}

private struct MealResponseItem: Decodable {
  let dayOfWeek: String
  let timeType: String
  // 생략된 이전 데이터는 휴무가 아니다. 값이 있으면 boolean만 디코딩된다.
  let isClosed: Bool?
  let menusByType: [MenuGroup]
}

private struct MenuGroup: Decodable {
  let menuType: String
  // 그룹별 휴무. 생략하면 끼니 단위 isClosed를 따른다. 값이 있으면 boolean만 디코딩된다.
  let isClosed: Bool?
  let sections: [MenuSection]
}

private struct MenuSection: Decodable {
  let sectionType: String
  let menus: [LocalizedMenu]
}

private struct InfoResponse: Decodable {
  let operatingHours: OperatingHoursResponse
}

private struct OperatingHoursResponse: Decodable {
  let weekday: OperatingPeriodResponse
  let weekend: OperatingPeriodResponse
}

private struct OperatingPeriodResponse: Decodable {
  let dormitory: CafeteriaHoursResponse?
  let student: CafeteriaHoursResponse?
  let faculty: CafeteriaHoursResponse?

  var allCafeterias: [CafeteriaHoursResponse] {
    [dormitory, student, faculty].compactMap { $0 }
  }

  func hours(for selection: WidgetMenuSelection) -> CafeteriaHoursResponse? {
    switch selection {
    case .dormKorean, .dormHalal: return dormitory
    case .student: return student
    case .faculty: return faculty
    }
  }
}

private struct CafeteriaHoursResponse: Decodable {
  let breakfast: TimeRangeResponse?
  let lunch: TimeRangeResponse?
  let dinner: TimeRangeResponse?

  func range(for meal: WidgetMealOfDay) -> TimeRangeResponse? {
    switch meal {
    case .breakfast: return breakfast
    case .lunch: return lunch
    case .dinner: return dinner
    }
  }
}

private struct TimeRangeResponse: Decodable, Hashable {
  let start: String
  let end: String

  var startMinutes: Int? { Self.minutes(from: start) }
  var endMinutes: Int? { Self.minutes(from: end) }

  private static func minutes(from value: String) -> Int? {
    let parts = value.split(separator: ":")
    guard parts.count == 2,
          let hour = Int(parts[0]),
          let minute = Int(parts[1]),
          (0...23).contains(hour),
          (0...59).contains(minute)
    else {
      return nil
    }
    return hour * 60 + minute
  }
}

enum OperatingStatus: Equatable {
  case beforeOpen(startMinutes: Int)
  case open
  case closingSoon(endMinutes: Int)
  case closed
  case noService
  case unavailable

  func localizedText(languageCode: String) -> String {
    let korean = languageCode == "ko"
    switch self {
    case .beforeOpen(let minutes):
      let time = String(format: "%02d:%02d", minutes / 60, minutes % 60)
      return korean ? "\(time) 운영 시작" : "Opens at \(time)"
    case .open: return korean ? "운영 중" : "Open"
    case .closingSoon(let minutes):
      let time = String(format: "%02d:%02d", minutes / 60, minutes % 60)
      return korean ? "\(time) 마감" : "Closes at \(time)"
    case .closed: return korean ? "운영 종료" : "Closed"
    case .noService: return korean ? "미운영" : "No service"
    case .unavailable: return korean ? "운영시간 정보 없음" : "Hours unavailable"
    }
  }

  var color: Color {
    switch self {
    case .open: return WidgetTextColor.brand
    case .closingSoon: return .primary
    case .closed, .noService, .beforeOpen, .unavailable:
      return WidgetTextColor.secondary
    }
  }
}

private enum WidgetTextColor {
  // Android 위젯과 같은 OKLCH 계열이다. 작은 텍스트가 각 시스템 배경에서
  // APCA |Lc| 약 75 이상을 유지하도록 라이트/다크 밝기를 분리한다.
  static let brand = adaptive(light: 0x147549, dark: 0x40E99B)
  static let secondary = adaptive(light: 0x526057, dark: 0xCECECE)

  private static func adaptive(light: UInt32, dark: UInt32) -> Color {
    Color(uiColor: UIColor { traits in
      UIColor(
        red: CGFloat((traits.userInterfaceStyle == .dark ? dark : light) >> 16 & 0xFF) / 255,
        green: CGFloat((traits.userInterfaceStyle == .dark ? dark : light) >> 8 & 0xFF) / 255,
        blue: CGFloat((traits.userInterfaceStyle == .dark ? dark : light) & 0xFF) / 255,
        alpha: 1
      )
    })
  }
}

struct WidgetSnapshot {
  let selection: WidgetMenuSelection
  let meal: WidgetMealOfDay
  let menu: [String]
  let status: OperatingStatus
}

// 한 timeline을 만드는 동안의 입력을 고정한다. WidgetKit entry마다 같은 주간
// JSON을 다시 읽지 않으면서도 다음 reload에서는 최신 파일을 다시 읽는다.
private struct WidgetTimelineInput {
  let info: InfoResponse?
  let currentMeal: MealResponse?
  let nextMeal: MealResponse?
}

/// 위젯에 표시할 메뉴명에서 끝의 공백 뒤 괄호 설명과 닫는 괄호만 있는 접두사를 제거한다.
func formatWidgetMenuItem(_ item: String) -> String {
  item
    .trimmingCharacters(in: .whitespacesAndNewlines)
    .replacingOccurrences(of: #"(?: +\([^()]*\))+$"#, with: "", options: .regularExpression)
    .replacingOccurrences(
      of: #"^[^()]+\)(?=\s*\S)"#,
      with: "",
      options: .regularExpression
    )
    .trimmingCharacters(in: .whitespacesAndNewlines)
}

func displayMenuItems(
  _ items: [String],
  limit: Int,
  languageCode: String
) -> [String] {
  guard limit > 0 else { return [] }
  guard items.count > limit else { return items }
  let remainingCount = items.count - limit
  let moreLabel = languageCode.hasPrefix("en")
    ? "+\(remainingCount) more"
    : "+\(remainingCount)개 더"
  return Array(items.prefix(limit)) + [moreLabel]
}

fileprivate struct BapUWidgetEntry: TimelineEntry {
  let date: Date
  let snapshot: WidgetSnapshot
  let languageCode: String?

  static let placeholder = BapUWidgetEntry(
    date: Date(),
    snapshot: WidgetSnapshot(
      selection: .dormKorean,
      meal: .lunch,
      menu: ["쌀밥", "된장찌개", "제육볶음", "오늘의 반찬"],
      status: .open
    ),
    languageCode: "ko"
  )

  static func languageUnavailable(at date: Date, selection: WidgetMenuSelection) -> BapUWidgetEntry {
    BapUWidgetEntry(
      date: date,
      snapshot: WidgetSnapshot(selection: selection, meal: .lunch, menu: [], status: .unavailable),
      languageCode: nil
    )
  }
}

struct WidgetCacheReader {
  private let decoder = JSONDecoder()
  private let containerURL: URL?
  private let languageCode: String

  init(
    containerURL: URL? = WidgetCacheReader.defaultContainerURL(),
    languageCode: String
  ) {
    self.containerURL = containerURL
    self.languageCode = languageCode
  }

  private static func defaultContainerURL() -> URL? {
    guard let appGroupIdentifier = WidgetContract.appGroupIdentifier,
          !appGroupIdentifier.isEmpty
    else {
      return nil
    }
    return FileManager.default.containerURL(
      forSecurityApplicationGroupIdentifier: appGroupIdentifier
    )
  }

  func snapshot(
    at date: Date,
    selection: WidgetMenuSelection = .dormKorean
  ) -> WidgetSnapshot {
    snapshot(at: date, selection: selection, input: loadTimelineInput())
  }

  private func snapshot(
    at date: Date,
    selection: WidgetMenuSelection,
    input: WidgetTimelineInput
  ) -> WidgetSnapshot {
    guard let hours = input.info else {
      return WidgetSnapshot(
        selection: selection,
        meal: .lunch,
        menu: [],
        status: .unavailable
      )
    }

    let period = periodResponse(from: hours, at: date)
    guard let meal = currentMeal(in: period, at: date) else {
      return WidgetSnapshot(
        selection: selection,
        meal: .lunch,
        menu: [],
        status: .unavailable
      )
    }

    let mealItem = readMealItem(at: date, meal: meal, selection: selection, input: input)
    let menu = readMenu(from: mealItem, selection: selection)
    let range = period.hours(for: selection)?.range(for: meal)
    return WidgetSnapshot(
      selection: selection,
      meal: meal,
      menu: menu,
      // 휴무로 판정된 그룹은 운영시간 기반 상태보다 우선해 운영 종료로 표시한다.
      status: isClosed(mealItem, selection: selection)
        ? .closed
        : operatingStatus(range: range, at: date)
    )
  }

  func timelineDates(
    after date: Date,
    selection: WidgetMenuSelection = .dormKorean
  ) -> [Date] {
    timelineDates(after: date, selection: selection, input: loadTimelineInput())
  }

  private func timelineDates(
    after date: Date,
    selection: WidgetMenuSelection,
    input: WidgetTimelineInput
  ) -> [Date] {
    guard let info = input.info else {
      return [date.addingTimeInterval(30 * 60)]
    }

    let period = periodResponse(from: info, at: date)
    var minutes = Set<Int>()
    for meal in WidgetMealOfDay.allCases {
      guard let range = period.hours(for: selection)?.range(for: meal),
            let start = range.startMinutes,
            let end = range.endMinutes
      else {
        continue
      }
      minutes.insert(start)
      minutes.insert(max(0, end - WidgetContract.closingSoonMinutes))
      minutes.insert(end)
    }

    // 표시 식당과 무관하게 메뉴의 끼니 전환은 전체 식당 종료 시각을 따른다.
    let breakfastEnds = period.allCafeterias.compactMap { $0.breakfast?.endMinutes }
    let lunchEnds = period.allCafeterias.compactMap { $0.lunch?.endMinutes }
    if let breakfastEnd = breakfastEnds.max() { minutes.insert(breakfastEnd + 1) }
    if let lunchEnd = lunchEnds.max() { minutes.insert(lunchEnd + 1) }

    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = WidgetContract.kst
    let startOfDay = calendar.startOfDay(for: date)
    let boundaries = minutes.compactMap {
      calendar.date(byAdding: .minute, value: $0, to: startOfDay)
    }
    let midnight = calendar.date(byAdding: .day, value: 1, to: startOfDay)!

    return (boundaries + [midnight])
      .filter { $0 > date }
      .sorted()
  }

  fileprivate func timelineEntries(
    from date: Date,
    selection: WidgetMenuSelection
  ) -> [BapUWidgetEntry] {
    let input = loadTimelineInput()
    let dates = [date] + timelineDates(after: date, selection: selection, input: input)
    return dates.map {
      BapUWidgetEntry(
        date: $0,
        snapshot: snapshot(at: $0, selection: selection, input: input),
        languageCode: languageCode
      )
    }
  }

  private func readMealItem(
    at date: Date,
    meal: WidgetMealOfDay,
    selection: WidgetMenuSelection,
    input: WidgetTimelineInput
  ) -> MealResponseItem? {
    guard let response = mealResponse(for: date, input: input) else {
      return nil
    }

    let weekday = dayOfWeek(at: date)
    return response.data
      .first { $0.cafeteria == selection.apiCafeteria }?
      .meals
      .first { $0.dayOfWeek == weekday && $0.timeType == meal.rawValue }
  }

  private func readMenu(
    from mealItem: MealResponseItem?,
    selection: WidgetMenuSelection
  ) -> [String] {
    selectedGroup(in: mealItem, selection: selection).map(regularMenu(of:)) ?? []
  }

  // Android와 같이 같은 menuType을 순서대로 보되, REGULAR 메뉴가 실제로
  // 존재하는 첫 그룹만 사용한다. 여러 그룹을 합쳐 중복 메뉴를 만들지 않는다.
  // 메뉴가 있는 그룹이 없으면 첫 그룹을 반환한다.
  private func selectedGroup(
    in mealItem: MealResponseItem?,
    selection: WidgetMenuSelection
  ) -> MenuGroup? {
    let groups = (mealItem?.menusByType ?? []).filter { $0.menuType == selection.apiMenuType }
    return groups.first { !regularMenu(of: $0).isEmpty } ?? groups.first
  }

  private func regularMenu(of group: MenuGroup) -> [String] {
    group.sections
      .filter { $0.sectionType == "REGULAR" }
      .flatMap(\.menus)
      .compactMap { $0.localizedName(for: languageCode) }
  }

  // 선택한 메뉴 그룹의 휴무 여부다. 그룹 값이 생략되었거나 해당 그룹이 없으면
  // 끼니 단위 isClosed를, 그것도 없으면 휴무가 아닌 것으로 본다.
  // 학생·교직원식당은 한식 그룹 하나만 가지므로 apiMenuType(KOREAN) 그룹을 따른다.
  private func isClosed(
    _ mealItem: MealResponseItem?,
    selection: WidgetMenuSelection
  ) -> Bool {
    selectedGroup(in: mealItem, selection: selection)?.isClosed
      ?? mealItem?.isClosed
      ?? false
  }

  private func mealResponse(for date: Date, input: WidgetTimelineInput) -> MealResponse? {
    let targetWeekStart = kstWeekIdentifier(for: date)
    for response in [input.currentMeal, input.nextMeal].compactMap({ $0 }) {
      if response.week.startDate == targetWeekStart { return response }
    }
    return nil
  }

  private func loadTimelineInput() -> WidgetTimelineInput {
    WidgetTimelineInput(
      info: decode(WidgetContract.infoCacheFile),
      currentMeal: decode(WidgetContract.mealCacheFile),
      nextMeal: decode(WidgetContract.nextMealCacheFile)
    )
  }

  private func periodResponse(from info: InfoResponse, at date: Date) -> OperatingPeriodResponse {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = WidgetContract.kst
    switch calendar.component(.weekday, from: date) {
    case 1, 7: return info.operatingHours.weekend
    default: return info.operatingHours.weekday
    }
  }

  private func currentMeal(in period: OperatingPeriodResponse, at date: Date) -> WidgetMealOfDay? {
    let breakfastEnd = period.allCafeterias.compactMap { $0.breakfast?.endMinutes }.max()
    let lunchEnd = period.allCafeterias.compactMap { $0.lunch?.endMinutes }.max()
    guard let breakfastEnd, let lunchEnd, breakfastEnd < lunchEnd else {
      return nil
    }

    let now = minuteOfDay(at: date)
    if now <= breakfastEnd { return .breakfast }
    if now <= lunchEnd { return .lunch }
    return .dinner
  }

  private func operatingStatus(range: TimeRangeResponse?, at date: Date) -> OperatingStatus {
    guard let range else { return .noService }
    guard let start = range.startMinutes, let end = range.endMinutes else { return .unavailable }
    let now = minuteOfDay(at: date)

    if now < start { return .beforeOpen(startMinutes: start) }
    if now < end {
      return end - now <= WidgetContract.closingSoonMinutes ? .closingSoon(endMinutes: end) : .open
    }
    return .closed
  }

  private func minuteOfDay(at date: Date) -> Int {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = WidgetContract.kst
    return calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
  }

  private func dayOfWeek(at date: Date) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = WidgetContract.kst
    return ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"][
      calendar.component(.weekday, from: date) - 1
    ]
  }

  private func decode<T: Decodable>(_ fileName: String) -> T? {
    guard let container = containerURL else { return nil }
    let url = container.appendingPathComponent(fileName)
    guard let data = try? Data(contentsOf: url) else { return nil }
    return try? decoder.decode(T.self, from: data)
  }

  private func kstWeekIdentifier(for date: Date) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = WidgetContract.kst
    calendar.firstWeekday = 2
    let startOfDay = calendar.startOfDay(for: date)
    let weekday = calendar.component(.weekday, from: startOfDay)
    let daysSinceMonday = (weekday + 5) % 7
    let monday = calendar.date(byAdding: .day, value: -daysSinceMonday, to: startOfDay)!
    let components = calendar.dateComponents([.year, .month, .day], from: monday)
    return String(format: "%04d-%02d-%02d", components.year!, components.month!, components.day!)
  }
}

#if !BAPU_WIDGET_TESTS
extension WidgetMenuSelection: AppEnum {
  static let typeDisplayRepresentation = TypeDisplayRepresentation(
    name: "widgetCafeteriaType"
  )
  static let caseDisplayRepresentations: [WidgetMenuSelection: DisplayRepresentation] = [
    .dormKorean: DisplayRepresentation(title: "widgetDormKorean"),
    .dormHalal: DisplayRepresentation(title: "widgetDormHalal"),
    .student: DisplayRepresentation(title: "widgetStudentCafeteria"),
    .faculty: DisplayRepresentation(title: "widgetFacultyCafeteria"),
  ]
}

struct BapUWidgetConfigurationIntent: WidgetConfigurationIntent {
  static let title: LocalizedStringResource = "widgetConfigurationTitle"
  static let description = IntentDescription("widgetConfigurationIntentDescription")

  @Parameter(title: "widgetCafeteriaParameter", default: .dormKorean)
  var cafeteria: WidgetMenuSelection
}

private struct BapUWidgetProvider: AppIntentTimelineProvider {
  func placeholder(in context: Context) -> BapUWidgetEntry {
    .placeholder
  }

  func snapshot(
    for configuration: BapUWidgetConfigurationIntent,
    in context: Context
  ) async -> BapUWidgetEntry {
    context.isPreview
      ? .placeholder
      : entry(
        at: Date(),
        selection: configuration.cafeteria
      )
  }

  func timeline(
    for configuration: BapUWidgetConfigurationIntent,
    in context: Context
  ) async -> Timeline<BapUWidgetEntry> {
    let now = Date()
    do {
      // 한 timeline의 메뉴와 라벨은 함께 읽은 저장 언어를 사용한다.
      let languageCode = try WidgetContract.loadLanguageCode()
      let entries = WidgetCacheReader(languageCode: languageCode).timelineEntries(
        from: now,
        selection: configuration.cafeteria
      )
      return Timeline(entries: entries, policy: .atEnd)
    } catch {
      NSLog("[BapU] widget language read failed: %@", String(describing: error))
      // WidgetKit은 실패 반환을 지원하지 않으므로 정상 메뉴 대신 준비 상태를 표시한다.
      return Timeline(
        entries: [.languageUnavailable(at: now, selection: configuration.cafeteria)],
        policy: .after(now.addingTimeInterval(30 * 60))
      )
    }
  }

  private func entry(at date: Date, selection: WidgetMenuSelection) -> BapUWidgetEntry {
    do {
      let languageCode = try WidgetContract.loadLanguageCode()
      return BapUWidgetEntry(
        date: date,
        snapshot: WidgetCacheReader(languageCode: languageCode).snapshot(at: date, selection: selection),
        languageCode: languageCode
      )
    } catch {
      NSLog("[BapU] widget language read failed: %@", String(describing: error))
      return .languageUnavailable(at: date, selection: selection)
    }
  }
}

private struct BapUWidgetView: View {
  let entry: BapUWidgetEntry

  // 헤더와 상태 영역의 세로 균형을 맞추기 위한 보정값이다. Apple은 기기별로
  // 달라지는 위젯 크기에 유연하게 대응하도록 권장하므로, 다양한 기기와 텍스트
  // 크기에서 비교한 뒤 이 고정 패딩의 제거 여부를 재검토한다.
  private let topContentPadding: CGFloat = 12
  private let bottomContentPadding: CGFloat = 8

  private let headerHorizontalPadding: CGFloat = 6
  private let headerToPanelSpacing: CGFloat = 8
  private let panelToStatusSpacing: CGFloat = 8
  private let minimumMenuPanelHeight: CGFloat = 88
  private let maximumMenuPanelHeight: CGFloat = 96
  private let menuItemSpacing: CGFloat = 4

  private var displayedMenu: [String] {
    guard let languageCode = entry.languageCode else { return [] }
    let limit = languageCode.hasPrefix("en") ? 5 : 7
    return displayMenuItems(
      entry.snapshot.menu.map(formatWidgetMenuItem).filter { !$0.isEmpty },
      limit: limit,
      languageCode: languageCode
    )
  }

  private var menuColumns: ([String], [String]) {
    let midpoint = (displayedMenu.count + 1) / 2
    return (
      Array(displayedMenu.prefix(midpoint)),
      Array(displayedMenu.dropFirst(midpoint))
    )
  }

  @ViewBuilder
  var body: some View {
    if let languageCode = entry.languageCode {
      localizedContent(languageCode: languageCode)
    } else {
      Text("앱에서 언어 설정을 완료해 주세요.\nOpen BapU to finish language setup.")
        .font(.custom("PretendardVariable-Regular", fixedSize: 12).weight(.medium))
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetURL(URL(string: "bapu://home"))
        .modifier(WidgetBackgroundModifier())
    }
  }

  private func localizedContent(languageCode: String) -> some View {
    VStack(spacing: 0) {
      HStack(alignment: .firstTextBaseline, spacing: 4) {
        Text(entry.snapshot.selection.localizedCafeteriaName(languageCode: languageCode))
          .font(.custom("PretendardVariable-Regular", fixedSize: 15).weight(.bold))
          .foregroundStyle(WidgetTextColor.brand)
          .lineLimit(1)
          .minimumScaleFactor(0.72)
        if let foodType = entry.snapshot.selection.localizedFoodTypeName(languageCode: languageCode) {
          Text(foodType)
            .font(.custom("PretendardVariable-Regular", fixedSize: 15).weight(.bold))
            .foregroundStyle(.primary)
            .lineLimit(1)
        }
        Spacer(minLength: 4)
        Text(entry.snapshot.meal.localizedName(languageCode: languageCode))
          .font(.custom("PretendardVariable-Regular", fixedSize: 14).weight(.bold))
          .foregroundStyle(.primary)
          .lineLimit(1)
      }
      .layoutPriority(2)
      .padding(.horizontal, headerHorizontalPadding)

      menuPanel(languageCode: languageCode)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .frame(
          minHeight: minimumMenuPanelHeight,
          maxHeight: maximumMenuPanelHeight,
          alignment: .topLeading
        )
        .padding(.top, headerToPanelSpacing)

      Text(entry.snapshot.status.localizedText(languageCode: languageCode))
        .font(.custom("PretendardVariable-Regular", fixedSize: 13).weight(.bold))
        .foregroundStyle(entry.snapshot.status.color)
        .lineLimit(1)
        .layoutPriority(2)
        .padding(.top, panelToStatusSpacing)
    }
    .padding(.top, topContentPadding)
    .padding(.bottom, bottomContentPadding)
    .frame(maxHeight: .infinity, alignment: .center)
    .accessibilityElement(children: .combine)
    .widgetURL(URL(string: "bapu://home"))
    .modifier(WidgetBackgroundModifier())
  }

  @ViewBuilder
  private func menuPanel(languageCode: String) -> some View {
    Group {
      if entry.snapshot.menu.isEmpty {
        Text(
          languageCode == "en"
            ? "No menu"
            : "메뉴 정보 없음"
        )
          .font(.custom("PretendardVariable-Regular", fixedSize: 12).weight(.medium))
          .foregroundStyle(WidgetTextColor.secondary)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
      } else {
        HStack(alignment: .top, spacing: 0) {
          menuColumn(menuColumns.0)
          Rectangle()
            .fill(Color.primary.opacity(0.08))
            .frame(width: 1)
            .padding(.vertical, 1)
            .padding(.horizontal, 10)
          menuColumn(menuColumns.1)
        }
      }
    }
    .padding(.horizontal, 13)
    .padding(.vertical, 9)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(
      LinearGradient(
        colors: [
          Color(uiColor: .secondarySystemBackground),
          Color(uiColor: .tertiarySystemBackground),
        ],
        startPoint: .top,
        endPoint: .bottom
      ),
      in: RoundedRectangle(cornerRadius: 13, style: .continuous)
    )
    .clipped()
  }

  private func menuColumn(_ items: [String]) -> some View {
    VStack(alignment: .leading, spacing: menuItemSpacing) {
      ForEach(Array(items.enumerated()), id: \.offset) { _, item in
        Text(item)
          .font(.custom("PretendardVariable-Regular", fixedSize: 12).weight(.medium))
          .foregroundStyle(.primary)
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    .frame(maxWidth: .infinity, alignment: .topLeading)
  }
}

private struct WidgetThemeModifier: ViewModifier {
  @Environment(\.colorScheme) private var systemColorScheme

  func body(content: Content) -> some View {
    let preferences = WidgetContract.appGroupIdentifier.flatMap { UserDefaults(suiteName: $0) }
    // 시스템 선택은 WidgetKit 환경을 유지하고 명시적 선택만 덮어쓴다.
    content.environment(\.colorScheme, savedWidgetColorScheme(in: preferences) ?? systemColorScheme)
  }
}

private struct WidgetBackgroundModifier: ViewModifier {
  @ViewBuilder
  func body(content: Content) -> some View {
    if #available(iOSApplicationExtension 17.0, *) {
      content.containerBackground(for: .widget) {
        Color(uiColor: .systemBackground)
      }
    } else {
      content.background(Color(uiColor: .systemBackground))
    }
  }
}

@main
struct BapUWidget: Widget {
  let kind = WidgetContract.kind

  var body: some WidgetConfiguration {
    AppIntentConfiguration(
      kind: kind,
      intent: BapUWidgetConfigurationIntent.self,
      provider: BapUWidgetProvider()
    ) { entry in
      BapUWidgetView(entry: entry)
        .modifier(WidgetThemeModifier())
    }
    .configurationDisplayName(LocalizedStringKey("widgetConfigurationDisplayName"))
    .description(LocalizedStringKey("widgetConfigurationDescription"))
    .supportedFamilies([.systemMedium])
  }
}
#endif
