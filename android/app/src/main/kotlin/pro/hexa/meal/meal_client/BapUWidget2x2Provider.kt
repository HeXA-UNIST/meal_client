package pro.hexa.meal.meal_client

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProviderInfo
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.provider.Settings
import android.util.Log
import android.util.SizeF
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import android.widget.TextView

class BapUWidget2x2Provider : BapUBaseWidgetProvider() {
    override fun performUpdate(context: Context, manager: AppWidgetManager, widgetId: Int, data: WidgetMealData, skipUnchanged: Boolean) =
        Companion.updateWidget(context, manager, widgetId, data, skipUnchanged)

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        for (id in appWidgetIds) {
            clearWidgetConfig(context, id)
            // 렌더 큐와 같은 순서로 정리해 삭제된 ID의 기록이 남지 않게 한다.
            BapUWidgetUpdateDispatcher.execute { renderCache.remove(id) }
        }
        // 일부 위젯만 지운 경우도 남은 식당에 맞춰 다음 경계를 다시 계산한다.
        val pending = goAsync()
        BapUWidgetUpdateDispatcher.execute {
            try {
                BapUWidgetScheduleManager.scheduleNext(context)
            } finally {
                pending.finish()
            }
        }
    }

    companion object {
        const val TAG = "BapUWidget2x2"
        private const val PREVIEW_SIGNATURE_VERSION = 1
        private const val KEY_GENERATED_PREVIEW_SIGNATURE = "generated_preview_signature"
        // Android 16+(remoteViewsProto)에서는 setWidgetPreview가 비동기 저장되므로
        // 직후 연달아 호출된 syncWidgetPreview가 저장 완료 전 0을 보고 rate limit을 소모하지 않게 보호한다.
        private const val PREVIEW_ASYNC_SAVE_GRACE_MS = 5_000L
        @Volatile
        private var lastRegisteredPreviewSignature: String? = null
        @Volatile
        private var lastRegisteredPreviewElapsedMs: Long = 0L
        private val renderCache = BapUWidgetRenderCache()

        /**
         * Android 15(API 35) 이상 위젯 선택기에 실제 렌더링 함수로 만든 생성형 미리보기를 등록한다.
         * 시스템 호출 빈도 제한(시간당 약 2회)을 지키기 위해 언어·화면 밀도·글자 배율·앱 버전이
         * 같고 시스템이 홈 화면 생성형 미리보기를 계속 보유 중인 경우에만 등록을 건너뛴다.
         */
        fun syncWidgetPreview(baseContext: Context, force: Boolean = false) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.VANILLA_ICE_CREAM) return
            try {
                val languageCode = BapUWidgetMealRepository.currentLanguageCode(baseContext)
                val config = baseContext.resources.configuration
                val versionCode = baseContext.packageManager
                    .getPackageInfo(baseContext.packageName, PackageManager.PackageInfoFlags.of(0))
                    .longVersionCode
                val signature = "$PREVIEW_SIGNATURE_VERSION|$versionCode|$languageCode|${config.densityDpi}|${config.fontScale}"
                val prefs = getWidgetConfigPrefs(baseContext)
                val manager = AppWidgetManager.getInstance(baseContext)
                val provider = ComponentName(baseContext, BapUWidget2x2Provider::class.java)
                val recentlyRegistered = lastRegisteredPreviewSignature == signature &&
                    SystemClock.elapsedRealtime() - lastRegisteredPreviewElapsedMs < PREVIEW_ASYNC_SAVE_GRACE_MS
                if (!force &&
                    prefs.getString(KEY_GENERATED_PREVIEW_SIGNATURE, null) == signature &&
                    (recentlyRegistered || hasGeneratedHomeScreenPreview(manager, baseContext.packageName, provider))
                ) return

                val preview = createPreviewRemoteViews(baseContext, languageCode)
                val applied = manager.setWidgetPreview(
                    provider,
                    AppWidgetProviderInfo.WIDGET_CATEGORY_HOME_SCREEN,
                    preview,
                )
                if (applied) {
                    lastRegisteredPreviewSignature = signature
                    lastRegisteredPreviewElapsedMs = SystemClock.elapsedRealtime()
                    prefs.edit().putString(KEY_GENERATED_PREVIEW_SIGNATURE, signature).apply()
                } else {
                    Log.d(TAG, "generated widget preview skipped (rate-limited)")
                }
            } catch (e: Exception) {
                logWidgetFailure("preview", e)
            }
        }

        internal fun hasGeneratedHomeScreenPreview(
            manager: AppWidgetManager,
            packageName: String,
            provider: ComponentName,
        ): Boolean {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.VANILLA_ICE_CREAM) return false
            val info = manager.getInstalledProvidersForPackage(packageName, null)
                .firstOrNull { it.provider == provider }
                ?: return false
            return (info.generatedPreviewCategories and AppWidgetProviderInfo.WIDGET_CATEGORY_HOME_SCREEN) != 0
        }

        internal fun createPreviewRemoteViews(baseContext: Context, languageCode: String): RemoteViews {
            val context = BapUWidgetMealRepository.localizedContext(baseContext, languageCode)
            val sampleMenu = context.getString(R.string.widget_preview_menu).split("\n")
            val sampleData = WidgetMealData(
                mealOfDay = WidgetMealOfDay.LUNCH.index,
                dormKoreanMenu = sampleMenu,
                operatingResults = mapOf(CAFE_DORM_KOREAN to OperatingResult(OperatingStatus.OPEN)),
                languageCode = languageCode,
            )
            val views = createRemoteViews(
                context = context,
                cafeteria = CAFE_DORM_KOREAN,
                data = sampleData,
                widthDp = WIDGET_PREVIEW_SIZE_DP,
                heightDp = WIDGET_PREVIEW_SIZE_DP,
                attachLaunchIntent = false,
            )
            // 생성형 미리보기는 런처 테마 전환에 맞춰 상태 글자색도 리소스로 바인딩한다.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                views.setColor(R.id.tv_status, "setTextColor", R.color.widget_status_open)
            }
            return views
        }

        @Suppress("DEPRECATION")
        fun updateWidget(baseContext: Context, manager: AppWidgetManager, widgetId: Int, data: WidgetMealData, skipUnchanged: Boolean = false) {
            // 메뉴와 라벨이 한 번 읽은 같은 언어를 사용한다.
            val context = BapUWidgetMealRepository.localizedContext(
                baseContext, requireNotNull(data.languageCode)
            )
            val options = manager.getAppWidgetOptions(widgetId)
            val cafeteria = loadSingleCafeteria(context, widgetId)
            val allowed = BapUWidgetScheduleManager.canScheduleExactAlarms(context)
            val sizes = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                options.getParcelableArrayList<SizeF>(AppWidgetManager.OPTION_APPWIDGET_SIZES)
                    ?.filter { it.width > 0f && it.height > 0f }?.distinct().orEmpty()
            } else emptyList()
            val fallbackSizes = listOf(
                options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH).toFloat() to
                    options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT).toFloat(),
                options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH).toFloat() to
                    options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT).toFloat(),
            )
            val inputs = WidgetRenderInputs(
                data, cafeteria,
                if (sizes.isEmpty()) fallbackSizes else sizes.map { it.width to it.height },
                context.resources.configuration.toString(), allowed,
            )
            renderCache.update(widgetId, inputs, skipUnchanged) {
                renderWidget(context, manager, widgetId, data, cafeteria, allowed, options, sizes)
            }
        }

        private fun renderWidget(
            context: Context, manager: AppWidgetManager, widgetId: Int, data: WidgetMealData,
            cafeteria: Int, allowed: Boolean, options: Bundle, sizes: List<SizeF>,
        ) {
            Log.d(TAG, "updateWidget id=$widgetId data=$data")
            if (!allowed) {
                val settingsIntent = Intent(
                    Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,
                    Uri.parse("package:${context.packageName}"),
                )
                val settingsPendingIntent = PendingIntent.getActivity(
                    context, 5101, settingsIntent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                )
                val notice = RemoteViews(context.packageName, R.layout.widget_exact_alarm_notice)
                notice.setTextViewText(
                    R.id.tv_exact_alarm_notice_body,
                    context.getString(R.string.widget_exact_alarm_notice_body),
                )
                notice.setTextViewText(
                    R.id.tv_exact_alarm_notice_action,
                    context.getString(R.string.widget_exact_alarm_notice_action),
                )
                notice.setOnClickPendingIntent(R.id.widget_root, settingsPendingIntent)
                manager.updateAppWidget(widgetId, notice)
                return
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                if (sizes.isNotEmpty()) {
                    Log.d(TAG, "using size-specific RemoteViews: $sizes")
                    val sizeViews = sizes.associateWith { size ->
                        createRemoteViews(context, cafeteria, data, size.width, size.height)
                    }
                    manager.updateAppWidget(widgetId, RemoteViews(sizeViews))
                    return
                }
            }

            manager.updateAppWidget(
                widgetId,
                createFallbackRemoteViews(context, cafeteria, data, options)
            )
        }

        /** 크기 목록이 없는 런처에도 각 방향의 실제 영역으로 측정한 뷰를 제공한다. */
        private fun createFallbackRemoteViews(
            context: Context, cafeteria: Int, data: WidgetMealData, options: Bundle,
        ): RemoteViews {
            val portraitWidth = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 0)
                .takeIf { it > 0 }?.toFloat() ?: 160f
            val portraitHeight = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 0)
                .takeIf { it > 0 }?.toFloat() ?: 150f
            val landscapeWidth = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, 0)
                .takeIf { it > 0 }?.toFloat() ?: portraitWidth
            val landscapeHeight = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 0)
                .takeIf { it > 0 }?.toFloat() ?: portraitHeight
            return RemoteViews(
                createRemoteViews(context, cafeteria, data, landscapeWidth, landscapeHeight),
                createRemoteViews(context, cafeteria, data, portraitWidth, portraitHeight),
            )
        }

        private fun createRemoteViews(
            context: Context,
            cafeteria: Int,
            data: WidgetMealData,
            widthDp: Float,
            heightDp: Float,
        ): RemoteViews = createRemoteViews(
            context = context,
            cafeteria = cafeteria,
            data = data,
            widthDp = widthDp,
            heightDp = heightDp,
            attachLaunchIntent = true,
        )

        private fun createRemoteViews(
            context: Context,
            cafeteria: Int,
            data: WidgetMealData,
            widthDp: Float,
            heightDp: Float,
            attachLaunchIntent: Boolean,
        ): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.widget_2x2)
            val cafeteriaName = context.getString(cafeteriaNameResId(cafeteria))
            val mealLabel = data.mealLabel(context)

            views.setTextViewText(R.id.tv_cafeteria_name, cafeteriaName)
            views.setTextViewText(R.id.tv_meal_of_day, mealLabel)
            views.bindFoodType(context, R.id.tv_food_type, cafeteria)

            val twoColumnMenu = usesTwoColumnMenu(widthDp)
            val menuSp   = WIDGET_MENU_MIN_TEXT_SP
            val statusSp = calcStatusTextSp(menuSp)
            val headerSp = calcHeaderTextSp(menuSp)
            // AppWidgetManager가 보고한 크기를 그대로 측정해야 최소 크기에서도 남는 메뉴
            // 높이를 온전히 사용한다. 전체 크기를 임의로 축소하면 고정 헤더/상태 영역 때문에
            // 축소분이 메뉴 영역에 집중되어 실제보다 한 줄 이상 일찍 말줄임된다.
            val widthPx  = dpToPx(context, widthDp).toInt()
            val heightPx = dpToPx(context, heightDp).toInt()

            val statusDisplay = data.operatingStatus(context, cafeteria)
            val showMealOfDay = showsWidgetMealOfDay(data.languageCode, widthDp)
            views.setViewVisibility(
                R.id.tv_meal_of_day,
                if (showMealOfDay) View.VISIBLE else View.GONE,
            )

            fun setup(root: View) {
                root.findViewById<TextView>(R.id.tv_cafeteria_name).apply {
                    text = cafeteriaName
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, headerSp)
                }
                root.findViewById<TextView>(R.id.tv_meal_of_day).apply {
                    visibility = if (showMealOfDay) View.VISIBLE else View.GONE
                    text = mealLabel
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, headerSp)
                }
                root.findViewById<TextView>(R.id.tv_food_type).apply {
                    val foodTypeResId = cafeteriaFoodTypeResId(cafeteria)
                    visibility = if (foodTypeResId != null) View.VISIBLE else View.GONE
                    if (foodTypeResId != null) text = context.getString(foodTypeResId)
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, headerSp)
                }
                root.findViewById<TextView>(R.id.tv_status).bindOperatingStatusForMeasure(statusDisplay, statusSp)
                root.findViewById<TextView>(R.id.tv_menu).apply {
                    visibility = if (twoColumnMenu) View.GONE else View.VISIBLE
                    setTextSize(TypedValue.COMPLEX_UNIT_SP, menuSp)
                }
                root.findViewById<View>(R.id.menu_columns).visibility =
                    if (twoColumnMenu) View.VISIBLE else View.GONE
                listOf(R.id.tv_menu_left, R.id.tv_menu_right).forEach { menuViewId ->
                    root.findViewById<TextView>(menuViewId)
                        .setTextSize(TypedValue.COMPLEX_UNIT_SP, menuSp)
                }
            }

            val items = data.menuItems(context, cafeteria)
            val menu = layoutWidgetMenu(context, widthPx, heightPx, items, twoColumnMenu, ::setup)
            val noMenuText = context.getString(R.string.widget_no_menu)
            val noMenuDescription = context.getString(R.string.widget_no_menu_description)
            if (twoColumnMenu) {
                views.setViewVisibility(R.id.tv_menu, View.GONE)
                views.setViewVisibility(R.id.menu_columns, View.VISIBLE)
                views.setTextViewText(R.id.tv_menu_left, menu.leftText)
                views.setTextViewText(R.id.tv_menu_right, menu.rightText)
                views.setContentDescription(
                    R.id.tv_menu_left,
                    if (menu.leftText == noMenuText) noMenuDescription else null,
                )
                views.setContentDescription(R.id.tv_menu_right, null)
                views.setInt(R.id.tv_menu_left, "setMaxLines", WIDGET_MENU_MAX_LINES_SAFETY_CAP)
                views.setInt(R.id.tv_menu_right, "setMaxLines", WIDGET_MENU_MAX_LINES_SAFETY_CAP)
            } else {
                views.setViewVisibility(R.id.tv_menu, View.VISIBLE)
                views.setViewVisibility(R.id.menu_columns, View.GONE)
                views.setTextViewText(R.id.tv_menu, menu.leftText)
                views.setContentDescription(
                    R.id.tv_menu,
                    if (menu.leftText == noMenuText) noMenuDescription else null,
                )
                views.setInt(R.id.tv_menu, "setMaxLines", WIDGET_MENU_MAX_LINES_SAFETY_CAP)
            }

            views.bindOperatingStatus(R.id.tv_status, statusDisplay)
            views.setContentDescription(
                R.id.tv_status,
                if (statusDisplay.second == noMenuText) {
                    context.getString(R.string.widget_no_status_description)
                } else {
                    null
                },
            )

            views.applyTextSizes(
                menu.textSizeSp, listOf(R.id.tv_menu, R.id.tv_menu_left, R.id.tv_menu_right),
                statusSp, listOf(R.id.tv_status),
                headerSp = headerSp,
                headerIds = listOf(R.id.tv_cafeteria_name, R.id.tv_food_type, R.id.tv_meal_of_day)
            )
            if (attachLaunchIntent) {
                views.setOnClickPendingIntent(R.id.widget_root, makeLaunchPendingIntent(context))
            }
            return views
        }
    }
}
