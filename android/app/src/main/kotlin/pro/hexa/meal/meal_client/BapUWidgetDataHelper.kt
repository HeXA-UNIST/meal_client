package pro.hexa.meal.meal_client

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences  // getWidgetConfigPrefs 에서 사용
import android.os.Build
import android.util.SizeF
import android.util.TypedValue
import android.view.LayoutInflater
import android.view.View
import android.widget.RemoteViews
import android.widget.TextView
import kotlin.math.roundToInt

/** 본문은 이 크기 아래로 축소하지 않고, 위젯 크기 여유에 맞춰 열 구성별 상한까지 확대한다. */
const val WIDGET_MENU_MIN_TEXT_SP = 12f
private val WIDGET_MENU_SINGLE_COLUMN_TEXT_SIZES_SP = floatArrayOf(12f, 12.5f, 13f)
private val WIDGET_MENU_TWO_COLUMN_TEXT_SIZES_SP = floatArrayOf(12f, 12.5f, 13f, 13.5f, 14f)
private const val WIDGET_MENU_SINGLE_COLUMN_REFERENCE_LINES = 7
private const val WIDGET_MENU_TWO_COLUMN_REFERENCE_LINES = 5
private const val WIDGET_MENU_SINGLE_COLUMN_REFERENCE_CHARS_PER_LINE = 9
private const val WIDGET_MENU_TWO_COLUMN_REFERENCE_CHARS_PER_LINE = 8
private val WIDGET_MENU_DESCRIPTION = Regex("(?: +\\([^()]*\\))+$")
private val WIDGET_MENU_LEADING_PREFIX = Regex("^[^()]+\\)(?=\\s*\\S)")

/** 실측 계산이 어긋나더라도 무한정 늘어나지 않도록 두는 하드 상한(안전장치). */
const val WIDGET_MENU_MAX_LINES_SAFETY_CAP = 20

/** TextView의 내용 높이와 부모가 배정한 높이 사이에서 발생할 수 있는 픽셀 반올림 오차. */
private const val WIDGET_MENU_MEASURE_ROUNDING_TOLERANCE_PX = 1

/** 설정 화면 미리보기(widget_config_single.xml)와 Android 15+ 생성형 미리보기의 대표 크기. */
const val WIDGET_PREVIEW_SIZE_DP = 180f

/** 영어 2칸 폭(및 180dp 미리보기)에서는 헤더 겹침을 막기 위해 식사 시간을 숨긴다. */
const val WIDGET_ENGLISH_MEAL_OF_DAY_MIN_WIDTH_DP = 190

/** AOSP Launcher3 셀 공식상 4칸 너비에 해당하는 최소 크기. */
const val WIDGET_TWO_COLUMN_MIN_WIDTH_DP = 250

// 위젯 인스턴스별 설정 저장용
private const val WIDGET_CONFIG_PREFS = "bapu_widget_config"

// ─── 식당 인덱스 상수 ────────────────────────────────────────────────────────
// 기존 0(기숙사)/1(학생)/2(교직원) 저장값과 하위 호환을 유지한다.
const val CAFE_DORM_KOREAN = 0   // 기숙사 한식
const val CAFE_DORM_HALAL  = 10  // 기숙사 할랄 (10 = 기존 1·2와 충돌 없음)
const val CAFE_STUDENT     = 1   // 학생 식당
const val CAFE_FACULTY     = 2   // 교직원 식당

/** UI 순서대로 나열한 식당 상수 목록 (설정 화면 항목 순서와 일치). */
val CAFE_OPTIONS = listOf(CAFE_DORM_KOREAN, CAFE_DORM_HALAL, CAFE_STUDENT, CAFE_FACULTY)

/** 식당 설정 화면에서 사용하는 이름 리소스 ID (선택 목록용). */
fun cafeteriaConfigNameResId(cafeteria: Int): Int = when (cafeteria) {
    CAFE_DORM_KOREAN -> R.string.cafeteria_dorm_korean
    CAFE_DORM_HALAL  -> R.string.cafeteria_dorm_halal
    CAFE_STUDENT     -> R.string.cafeteria_student
    CAFE_FACULTY     -> R.string.cafeteria_faculty
    else             -> R.string.cafeteria_student
}

fun getWidgetConfigPrefs(context: Context): SharedPreferences =
    context.getSharedPreferences(WIDGET_CONFIG_PREFS, Context.MODE_PRIVATE)

data class WidgetMenuLayout(
    val textSizeSp: Float,
    val leftText: String,
    val rightText: String = "",
)

/** 위젯에 표시할 메뉴명에서 끝의 공백 뒤 괄호 설명과 닫는 괄호만 있는 접두사를 제거한다. */
internal fun formatWidgetMenuItem(item: String): String =
    item.trim()
        .replace(WIDGET_MENU_DESCRIPTION, "")
        .replaceFirst(WIDGET_MENU_LEADING_PREFIX, "")
        .trim()

/** 위젯 크기로 본문 크기를 고정하고, 실제 메뉴가 넘치면 부분 말줄임한다. */
fun layoutWidgetMenu(
    context: Context,
    widthPx: Int,
    heightPx: Int,
    items: List<String>,
    twoColumns: Boolean,
    setup: (View) -> Unit,
): WidgetMenuLayout {
    val menuIds = if (twoColumns) listOf(R.id.tv_menu_left, R.id.tv_menu_right) else listOf(R.id.tv_menu)
    val textSizeSp = menuTextSizeForWidget(context, widthPx, heightPx, menuIds, setup)
    fun setupFixedSize(root: View) {
        setup(root)
        menuIds.forEach { root.findViewById<TextView>(it).setTextSize(TypedValue.COMPLEX_UNIT_SP, textSizeSp) }
    }

    val filtered = items.map(::formatWidgetMenuItem).filter { it.isNotEmpty() }
    if (filtered.isEmpty()) {
        return WidgetMenuLayout(textSizeSp, context.getString(R.string.widget_no_menu))
    }

    if (!twoColumns) {
        return WidgetMenuLayout(
            textSizeSp,
            truncateMenuByRealLayout(context, R.layout.widget_2x2, R.id.tv_menu, widthPx, heightPx, filtered, ::setupFixedSize),
        )
    }

    val (left, right) = truncateMenuTwoColumnsByRealLayout(
        context, R.layout.widget_2x2, R.id.tv_menu_left, R.id.tv_menu_right,
        widthPx, heightPx, filtered, ::setupFixedSize,
    )
    return WidgetMenuLayout(textSizeSp, left, right)
}

/** 헤더에 식사 시간(아침/점심/저녁)을 함께 표시할지 결정한다. */
fun showsWidgetMealOfDay(languageCode: String?, widthDp: Number): Boolean =
    languageCode?.startsWith("en") != true || widthDp.toFloat() >= WIDGET_ENGLISH_MEAL_OF_DAY_MIN_WIDTH_DP

/** 위젯 크기와 열 구성만으로 고정 샘플을 실측해 본문 크기를 고른다. */
private fun menuTextSizeForWidget(
    context: Context,
    widthPx: Int,
    heightPx: Int,
    menuIds: List<Int>,
    setup: (View) -> Unit,
): Float {
    val root = LayoutInflater.from(context).inflate(R.layout.widget_2x2, null)
    setup(root)
    // 식당명·끼니·운영상태 문구가 바뀌어도 같은 크기의 위젯은 같은 폰트를 쓴다.
    // 실제 문구의 줄바꿈으로 공간이 줄어들면 이후 실제 레이아웃에서 말줄임한다.
    root.findViewById<TextView>(R.id.tv_food_type).visibility = View.VISIBLE
    root.findViewById<TextView>(R.id.tv_meal_of_day).visibility = View.VISIBLE
    listOf(R.id.tv_cafeteria_name, R.id.tv_food_type, R.id.tv_meal_of_day, R.id.tv_status).forEach {
        root.findViewById<TextView>(it).text = "가"
    }
    val menuViews = menuIds.map { id ->
        root.findViewById<TextView>(id).apply {
            text = "가"
            maxLines = Int.MAX_VALUE
        }
    }
    root.measure(
        View.MeasureSpec.makeMeasureSpec(widthPx, View.MeasureSpec.EXACTLY),
        View.MeasureSpec.makeMeasureSpec(heightPx, View.MeasureSpec.EXACTLY),
    )
    val menu = menuViews.minBy { it.measuredWidth }
    val assignedHeight = menuViews.minOf { it.measuredHeight }
    val widthSpec = View.MeasureSpec.makeMeasureSpec(menu.measuredWidth, View.MeasureSpec.EXACTLY)
    val twoColumns = menuIds.size > 1
    val textSizesSp = if (twoColumns) {
        WIDGET_MENU_TWO_COLUMN_TEXT_SIZES_SP
    } else {
        WIDGET_MENU_SINGLE_COLUMN_TEXT_SIZES_SP
    }
    val referenceLines = if (twoColumns) {
        WIDGET_MENU_TWO_COLUMN_REFERENCE_LINES
    } else {
        WIDGET_MENU_SINGLE_COLUMN_REFERENCE_LINES
    }
    val referenceCharsPerLine = if (twoColumns) {
        WIDGET_MENU_TWO_COLUMN_REFERENCE_CHARS_PER_LINE
    } else {
        WIDGET_MENU_SINGLE_COLUMN_REFERENCE_CHARS_PER_LINE
    }
    val referenceLine = "가".repeat(referenceCharsPerLine)
    menu.text = List(referenceLines) { referenceLine }.joinToString("\n")

    return textSizesSp.reversed().firstOrNull { size ->
        menu.setTextSize(TypedValue.COMPLEX_UNIT_SP, size)
        menu.measure(widthSpec, View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED))
        menu.lineCount == referenceLines &&
            fitsWithinWidgetMenuHeight(menu.measuredHeight, assignedHeight)
    } ?: WIDGET_MENU_MIN_TEXT_SP
}

/**
 * [layoutResId] 위젯 레이아웃을 오프스크린으로 inflate & measure 해서, [menuViewId] TextView가
 * 후보 텍스트를 실제로 필요한 만큼 그리려면 배정된 높이를 넘는지(=화면에서 다른 뷰와 겹치게
 * 되는지) 직접 확인한다. 넘치면 앞 메뉴는 유지하고 마지막 메뉴의 표시 가능한 부분 뒤에
 * 말줄임표를 붙인다.
 *
 * 실제 위젯과 같은 시스템 글꼴·텍스트 크기·여백을 적용한 레이아웃으로 측정한다.
 * 글자 폭만 따로 추정하지 않고 헤더·운영상태가 차지하는 공간과 메뉴 줄바꿈까지
 * 안드로이드의 레이아웃 계산에 맡긴다.
 *
 * @param setup 헤더/운영상태/텍스트 크기 등 메뉴를 뺀 나머지를 채우는 콜백. 후보마다 새로
 *              inflate 하므로 매번 호출된다.
 */
fun truncateMenuByRealLayout(
    context: Context,
    layoutResId: Int,
    menuViewId: Int,
    widthPx: Int,
    heightPx: Int,
    items: List<String>,
    setup: (root: View) -> Unit
): String {
    val filtered = items.filter { it.isNotEmpty() }
    if (filtered.isEmpty()) return context.getString(R.string.widget_no_menu)

    fun fits(text: String): Boolean {
        val root = LayoutInflater.from(context).inflate(layoutResId, null)
        setup(root)
        val menuView = root.findViewById<TextView>(menuViewId)
        // 필요한 높이가 표시 상한에 의해 축소되지 않도록 전체 내용을 측정한다.
        menuView.maxLines = Int.MAX_VALUE
        menuView.text = text

        // 1단계: 실제 위젯 크기로 전체 레이아웃을 측정해서 tv_menu에 배정되는 높이를 구한다.
        root.measure(
            View.MeasureSpec.makeMeasureSpec(widthPx, View.MeasureSpec.EXACTLY),
            View.MeasureSpec.makeMeasureSpec(heightPx, View.MeasureSpec.EXACTLY)
        )
        val assignedHeight = menuView.measuredHeight
        val menuWidthSpec = View.MeasureSpec.makeMeasureSpec(menuView.measuredWidth, View.MeasureSpec.EXACTLY)

        // 2단계: 폭/높이 둘 다 EXACTLY로 측정하면 TextView가 내용 기반 계산을 건너뛰어
        // getLayout()이 비어있을 수 있다. 같은 텍스트/폭으로 menuView만 높이 제한 없이
        // 다시 측정해서 실제로 필요한 높이를 직접 얻는다.
        menuView.measure(menuWidthSpec, View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED))
        val neededHeight = menuView.measuredHeight

        return menuView.lineCount <= WIDGET_MENU_MAX_LINES_SAFETY_CAP &&
            fitsWithinWidgetMenuHeight(neededHeight, assignedHeight)
    }

    val fullMenu = filtered.joinToString("\n")
    if (fits(fullMenu)) return fullMenu

    for (visibleCount in filtered.size downTo 1) {
        truncateLastMenuItem(filtered.take(visibleCount)) { candidate ->
            fits(candidate.joinToString("\n"))
        }?.let { return it.joinToString("\n") }
    }
    return "…"
}

/** 4칸 이상으로 넓힌 위젯에서 메뉴를 2열로 표시할지 결정한다. */
fun usesTwoColumnMenu(widthDp: Number): Boolean = widthDp.toFloat() >= WIDGET_TWO_COLUMN_MIN_WIDTH_DP

/** 앞 메뉴를 보존하면서 실측 공간에 들어가는 마지막 메뉴의 가장 긴 앞부분을 찾는다. */
internal fun truncateLastMenuItem(
    items: List<String>,
    fits: (List<String>) -> Boolean,
): List<String>? {
    val precedingItems = items.dropLast(1)
    val lastItem = items.last()
    val ellipsisOnly = precedingItems + "…"
    // 앞 메뉴만으로 이미 넘치면 문자별 실측을 반복하지 않고 항목 수를 줄인다.
    if (!fits(ellipsisOnly)) return null
    // 코드 포인트 경계에서만 잘라 이모지 등의 UTF-16 서로게이트 쌍을 보존한다.
    val characterCount = lastItem.codePointCount(0, lastItem.length)
    var low = 1
    var high = characterCount
    var best = ellipsisOnly
    while (low <= high) {
        val count = (low + high) / 2
        val end = lastItem.offsetByCodePoints(0, count)
        val candidate = precedingItems + (lastItem.substring(0, end).trimEnd() + "…")
        if (fits(candidate)) {
            best = candidate
            low = count + 1
        } else {
            high = count - 1
        }
    }
    return best
}

/** 읽는 순서를 유지하면서 앞 절반은 왼쪽, 나머지는 오른쪽 열에 배치한다. */
fun splitMenuItemsIntoColumns(items: List<String>): Pair<List<String>, List<String>> {
    val splitIndex = (items.size + 1) / 2
    return items.take(splitIndex) to items.drop(splitIndex)
}

/**
 * 2열 메뉴 레이아웃을 실제 크기로 측정해 두 열에 들어가는 가장 긴 앞부분을 찾는다.
 * 모든 항목이 들어가지 않으면 마지막 표시 메뉴 뒤에 말줄임표를 붙인다.
 */
fun truncateMenuTwoColumnsByRealLayout(
    context: Context,
    layoutResId: Int,
    leftMenuViewId: Int,
    rightMenuViewId: Int,
    widthPx: Int,
    heightPx: Int,
    items: List<String>,
    setup: (root: View) -> Unit
): Pair<String, String> {
    val filtered = items.filter { it.isNotEmpty() }
    if (filtered.isEmpty()) return context.getString(R.string.widget_no_menu) to ""

    fun fits(left: String, right: String): Boolean {
        val root = LayoutInflater.from(context).inflate(layoutResId, null)
        setup(root)
        val menuViews = listOf(
            root.findViewById<TextView>(leftMenuViewId),
            root.findViewById<TextView>(rightMenuViewId)
        )
        menuViews[0].text = left
        menuViews[1].text = right
        menuViews.forEach { it.maxLines = Int.MAX_VALUE }

        root.measure(
            View.MeasureSpec.makeMeasureSpec(widthPx, View.MeasureSpec.EXACTLY),
            View.MeasureSpec.makeMeasureSpec(heightPx, View.MeasureSpec.EXACTLY)
        )

        return menuViews.all { menuView ->
            val assignedHeight = menuView.measuredHeight
            val widthSpec = View.MeasureSpec.makeMeasureSpec(menuView.measuredWidth, View.MeasureSpec.EXACTLY)
            menuView.measure(widthSpec, View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED))
            menuView.lineCount <= WIDGET_MENU_MAX_LINES_SAFETY_CAP &&
                fitsWithinWidgetMenuHeight(menuView.measuredHeight, assignedHeight)
        }
    }

    fun fittingColumns(displayItems: List<String>): Pair<String, String>? {
        if (displayItems.size == 1) {
            val text = displayItems.single()
            return if (fits(text, "")) text to "" else null
        }

        val (balancedLeftItems, balancedRightItems) = splitMenuItemsIntoColumns(displayItems)
        val balancedLeft = balancedLeftItems.joinToString("\n")
        val balancedRight = balancedRightItems.joinToString("\n")
        if (fits(balancedLeft, balancedRight)) return balancedLeft to balancedRight

        val balancedSplit = (displayItems.size + 1) / 2
        val splitCandidates = (1 until displayItems.size)
            .filter { it != balancedSplit }
            .sortedBy { splitIndex -> kotlin.math.abs(splitIndex - balancedSplit) }
        for (splitIndex in splitCandidates) {
            val left = displayItems.take(splitIndex).joinToString("\n")
            val right = displayItems.drop(splitIndex).joinToString("\n")
            if (fits(left, right)) return left to right
        }
        return null
    }

    fittingColumns(filtered)?.let { return it }
    for (visibleCount in filtered.size downTo 1) {
        val displayItems = truncateLastMenuItem(filtered.take(visibleCount)) {
            fittingColumns(it) != null
        }
        if (displayItems != null) return requireNotNull(fittingColumns(displayItems))
    }
    return "…" to ""
}

/** 실제 레이아웃 측정 과정의 1px 반올림 차이만 허용하고, 내용 한 줄의 초과는 거부한다. */
internal fun fitsWithinWidgetMenuHeight(neededHeight: Int, assignedHeight: Int): Boolean =
    neededHeight <= assignedHeight + WIDGET_MENU_MEASURE_ROUNDING_TOLERANCE_PX

data class OperatingPeriod(val startH: Int, val startM: Int, val endH: Int, val endM: Int)

enum class OperatingStatus {
    BEFORE_OPEN, OPEN, CLOSING_SOON, CLOSED,
    /** 오늘 이 식당/끼니의 운영시간 자체가 없음 (예: 주말 학생·교직원 식당, 교직원 조식). */
    NO_SERVICE,
}

/**
 * @param nextStartH/[nextStartM] BEFORE_OPEN일 때 다음 운영 시작 시각 ("17:30부터 운영" 등에 사용).
 *        BEFORE_OPEN 외 상태에서는 의미 없음(0).
 * @param endH/[endM] CLOSING_SOON일 때 표시할 운영 종료 시각.
 */
data class OperatingResult(
    val status: OperatingStatus,
    val nextStartH: Int = 0,
    val nextStartM: Int = 0,
    val endH: Int = 0,
    val endM: Int = 0,
)

// ─── 위젯 인스턴스별 식당 설정 ───────────────────────────────────────────────

fun loadSingleCafeteria(context: Context, widgetId: Int): Int =
    getWidgetConfigPrefs(context).getInt("config_${widgetId}_cafeteria", CAFE_DORM_KOREAN)

fun saveSingleCafeteria(context: Context, widgetId: Int, cafeteria: Int) =
    getWidgetConfigPrefs(context).edit()
        .putInt("config_${widgetId}_cafeteria", cafeteria)
        .apply()

fun clearWidgetConfig(context: Context, widgetId: Int) =
    getWidgetConfigPrefs(context).edit()
        .remove("config_${widgetId}_cafeteria")
        // 과거 Dual 위젯이 쓰던 키 — 남아있을 수 있어 함께 정리한다.
        .remove("config_${widgetId}_cafeteria_0")
        .remove("config_${widgetId}_cafeteria_1")
        .apply()

// ─── 식당 인덱스 → 리소스 매핑 ──────────────────────────────────────────────

/** 위젯 헤더에 표시하는 식당 이름 리소스 (기숙사 한식/할랄 모두 "기숙사 식당"). */
fun cafeteriaNameResId(cafeteria: Int): Int = when (cafeteria) {
    CAFE_DORM_KOREAN, CAFE_DORM_HALAL -> R.string.cafeteria_dormitory
    CAFE_STUDENT                       -> R.string.cafeteria_student
    CAFE_FACULTY                       -> R.string.cafeteria_faculty
    else                               -> R.string.cafeteria_student
}

/**
 * 헤더 옆에 표시할 음식 종류 리소스 ID.
 * 기숙사 식당만 음식 종류를 표시하며 null이면 tv_food_type을 GONE으로 설정한다.
 */
fun cafeteriaFoodTypeResId(cafeteria: Int): Int? = when (cafeteria) {
    CAFE_DORM_KOREAN -> R.string.food_korean
    CAFE_DORM_HALAL  -> R.string.food_halal
    else             -> null
}

fun mealOfDayResId(mealOfDay: Int): Int = when (mealOfDay) {
    0 -> R.string.meal_breakfast
    1 -> R.string.meal_lunch
    else -> R.string.meal_dinner
}

// ─── 기기별 동적 텍스트 크기 계산 ─────────────────────────────────────────────

/** 메뉴 sp 에서 운영 상태 텍스트 sp 를 계산한다 (시안 비율: 메뉴보다 1sp 작게, 최소 8sp). */
fun calcStatusTextSp(menuSp: Float): Float = (menuSp - 1f).coerceAtLeast(8f)

/** 메뉴 sp 에서 헤더(식당명·음식종류) 텍스트 sp 를 계산한다 (시안 비율: 메뉴보다 1sp 크게). */
fun calcHeaderTextSp(menuSp: Float): Float = menuSp + 1f

/** dp 값을 현재 기기의 실제 px 로 변환한다. */
fun dpToPx(context: Context, dp: Float): Float =
    TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, dp, context.resources.displayMetrics)

/**
 * RemoteViews 에 메뉴/상태/헤더 텍스트 크기를 일괄 적용한다.
 * SP 단위로 설정하므로 사용자의 글자 크기 접근성 설정도 반영된다.
 */
fun RemoteViews.applyTextSizes(
    menuSp: Float, menuIds: List<Int>,
    statusSp: Float, statusIds: List<Int>,
    headerSp: Float = menuSp + 1f, headerIds: List<Int> = emptyList()
) {
    for (id in menuIds)   setTextViewTextSize(id, TypedValue.COMPLEX_UNIT_SP, menuSp)
    for (id in statusIds) setTextViewTextSize(id, TypedValue.COMPLEX_UNIT_SP, statusSp)
    for (id in headerIds) setTextViewTextSize(id, TypedValue.COMPLEX_UNIT_SP, headerSp)
}

/**
 * cafeteria/mealOfDay 기준 운영 상태의 (색상, 표시 문구)를 반환한다.
 * 메뉴에 실제로 쓸 수 있는 높이를 계산할 때도 이 문구를 그대로 실측에 사용해야 하므로
 * RemoteViews 에 바로 적용하지 않고 별도 함수로 분리되어 있다.
 *
 * info.json 캐시 자체를 못 불러온 경우(운영시간 데이터 없음)는 상태 줄을 숨기지 않고
 * "-"로 표시한다 — 오늘 미운영(NO_SERVICE, "미운영")과는 다른, "몰라서 못 보여줌" 상태.
 */
fun operatingStatusDisplay(context: Context, result: OperatingResult?): Pair<Int, String> {
    result
        ?: return Pair(context.getColor(R.color.widget_status_closed), context.getString(R.string.widget_no_menu))
    return when (result.status) {
        OperatingStatus.BEFORE_OPEN  -> Pair(
            context.getColor(R.color.widget_status_before),
            context.getString(R.string.status_before_open, result.nextStartH, result.nextStartM)
        )
        OperatingStatus.OPEN         -> Pair(
            context.getColor(R.color.widget_status_open),
            context.getString(R.string.status_open)
        )
        OperatingStatus.CLOSING_SOON -> Pair(
            context.getColor(R.color.widget_status_closing),
            context.getString(R.string.status_closing_soon, result.endH, result.endM)
        )
        OperatingStatus.CLOSED       -> Pair(
            context.getColor(R.color.widget_status_closed),
            context.getString(R.string.status_closed)
        )
        OperatingStatus.NO_SERVICE   -> Pair(
            context.getColor(R.color.widget_status_closed),
            context.getString(R.string.status_no_service)
        )
    }
}

fun RemoteViews.bindOperatingStatus(statusViewId: Int, display: Pair<Int, String>) {
    setViewVisibility(statusViewId, View.VISIBLE)
    setTextViewText(statusViewId, display.second)
    setTextColor(statusViewId, display.first)
}

fun TextView.bindOperatingStatusForMeasure(display: Pair<Int, String>, statusSp: Float) {
    visibility = View.VISIBLE
    text = display.second
    setTextSize(TypedValue.COMPLEX_UNIT_SP, statusSp)
}

/** 위젯을 탭하면 앱을 실행하는 PendingIntent 를 만든다. */
fun makeLaunchPendingIntent(context: Context): PendingIntent {
    val intent = context.packageManager.getLaunchIntentForPackage(context.packageName)
        ?: Intent(Intent.ACTION_MAIN).apply {
            setPackage(context.packageName)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
    return PendingIntent.getActivity(
        context, 0, intent,
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
    )
}

/**
 * RemoteViews 에 cafeteria 인덱스에 맞는 음식 종류 라벨을 설정한다.
 * 기숙사가 아니면 tv_food_type 을 GONE 처리한다.
 */
fun RemoteViews.bindFoodType(context: Context, tvFoodType: Int, cafeteria: Int) {
    val resId = cafeteriaFoodTypeResId(cafeteria)
    if (resId != null) {
        setViewVisibility(tvFoodType, android.view.View.VISIBLE)
        setTextViewText(tvFoodType, context.getString(resId))
    } else {
        setViewVisibility(tvFoodType, android.view.View.GONE)
    }
}

/**
 * AOSP Launcher3 셀 공식(70×n − 30dp)으로 위젯 dp 크기를 추정 셀 크기(예: "2x2", "4x2")로 바꾼다.
 */
internal fun androidWidgetCellSize(widthDp: Float, heightDp: Float): Pair<Int, Int>? {
    if (!widthDp.isFinite() || !heightDp.isFinite() || widthDp <= 0f || heightDp <= 0f) return null
    val widthCells = ((widthDp + 30f) / 70f).roundToInt().coerceAtLeast(1)
    val heightCells = ((heightDp + 30f) / 70f).roundToInt().coerceAtLeast(1)
    return widthCells to heightCells
}

internal fun androidWidgetCellSizeLabel(widthDp: Float, heightDp: Float): String? =
    androidWidgetCellSize(widthDp, heightDp)?.let { (w, h) -> "${w}x${h}" }

/**
 * 설치된 Android 위젯들의 세로 기준 추정 셀 크기 목록(중복 제거·정렬)을 반환한다.
 */
@Suppress("DEPRECATION")
fun resolveAndroidWidgetSizeLabels(context: Context): List<String> {
    val manager = AppWidgetManager.getInstance(context)
    val provider = ComponentName(context, BapUWidget2x2Provider::class.java)
    val widgetIds = manager.getAppWidgetIds(provider)
    if (widgetIds.isEmpty()) return emptyList()

    val cells = mutableSetOf<Pair<Int, Int>>()
    for (widgetId in widgetIds) {
        val options = manager.getAppWidgetOptions(widgetId)
        val portrait = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            options.getParcelableArrayList<SizeF>(AppWidgetManager.OPTION_APPWIDGET_SIZES)
                ?.filter { it.width.isFinite() && it.height.isFinite() && it.width > 0f && it.height > 0f }
                ?.minByOrNull { it.width }
        } else null
        val widthDp = portrait?.width
            ?: options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 0).toFloat()
        val heightDp = portrait?.height
            ?: options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 0).toFloat()
        androidWidgetCellSize(widthDp, heightDp)?.let { cells.add(it) }
    }
    return cells
        .sortedWith(compareBy<Pair<Int, Int>>({ it.first }, { it.second }))
        .map { (w, h) -> "${w}x${h}" }
}
