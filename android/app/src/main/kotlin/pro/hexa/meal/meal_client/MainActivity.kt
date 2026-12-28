package pro.hexa.meal.meal_client

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        BapUWidgetUpdateDispatcher.execute {
            BapUWidget2x2Provider.syncWidgetPreview(applicationContext)
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger,
            "pro.hexa.meal.meal_client/meal_background_refresh").setMethodCallHandler { call, result ->
            if (call.method != "postpone") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val notBeforeMillis = (call.arguments as? Number)?.toLong()
            if (notBeforeMillis == null) {
                result.error("INVALID_TIME", "Next refresh time is required", null)
                return@setMethodCallHandler
            }
            BapUWidgetUpdateDispatcher.execute {
                try {
                    BapUMealBackgroundRefresh.postpone(applicationContext, notBeforeMillis)
                    runOnUiThread { result.success(null) }
                } catch (error: Exception) {
                    runOnUiThread { result.error("SCHEDULE_FAILED", error.message, null) }
                }
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "pro.hexa.meal.meal_client/widget_shared_storage",
        ).setMethodCallHandler { call, result ->
            if (call.method != "getAndroidWidgetSizes") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            BapUWidgetUpdateDispatcher.execute {
                try {
                    val sizes = resolveAndroidWidgetSizeLabels(applicationContext)
                    runOnUiThread { result.success(sizes) }
                } catch (error: Exception) {
                    runOnUiThread { result.error("WIDGET_SIZES_FAILED", error.message, null) }
                }
            }
        }
    }
}
